use std::collections::{HashMap, HashSet};
use std::ffi::OsStr;
use std::future::Future;
use std::sync::Arc;
use std::time::{Duration, Instant};

use bitflags::bitflags;
use futures_util::StreamExt;
use http::{Method, Request};
use http_body_util::{BodyExt, Full};
use hyper::body::Bytes;
use hyper::client::conn::http1;
use hyper_util::rt::TokioIo;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use tokio::io::{AsyncRead, AsyncWrite};
use tokio::net::{TcpStream, UnixStream};
use tokio::sync::{Notify, watch};
use zbus::{Connection, MatchRule, MessageStream, OwnedObjectPath, proxy};

use crate::error::{Error, Result, ResultExt};
use crate::proto::Topic;

const TS_SOCKET: &str = "/run/tailscale/tailscaled.sock";
const TS_HOST: &str = "local-tailscaled.sock";
const ZT_ADDR: &str = "127.0.0.1:9993";

bitflags! {

    struct IpnWatchOpt: u32 {
        const INITIAL_STATE   = 1 << 1;
        const NO_PRIVATE_KEYS = 1 << 4;
    }
}
const WG_PREFIX: &str = "wg-quick-";
const WG_SUFFIX: &str = ".service";

const LIVE_EVERY: Duration = Duration::from_secs(3);
const IDLE_EVERY: Duration = Duration::from_secs(30);
const IO_TIMEOUT: Duration = Duration::from_secs(5);

#[derive(Clone, Serialize)]
#[serde(untagged)]
enum Provider<T> {
    Ready(T),
    Down { available: bool, missing: bool, error: String },
}

impl<T> Provider<T> {
    fn down(missing: bool, error: String) -> Self {
        Self::Down { available: false, missing, error }
    }
}

#[derive(Default, Clone, Serialize)]
struct VpnState {
    #[serde(skip_serializing_if = "Option::is_none")]
    tailscale: Option<Provider<TsSnapshot>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    zerotier: Option<Provider<ZtSnapshot>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    warp: Option<Provider<WarpSnapshot>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    wireguard: Option<Provider<WgSnapshot>>,
}

#[derive(Clone)]
struct Shared {
    state: watch::Sender<VpnState>,
    topic: Topic,
    live: watch::Receiver<bool>,

    wake: Arc<Notify>,
}

impl Shared {
    fn update(&self, f: impl FnOnce(&mut VpnState)) {
        self.state.send_modify(|s| {
            f(s);
            self.topic.set(&*s);
        });
    }

    async fn tick(&self) {
        let mut live = self.live.clone();
        let every = if *live.borrow_and_update() { LIVE_EVERY } else { IDLE_EVERY };
        tokio::select! {
            _ = tokio::time::sleep(every) => {}
            _ = live.changed() => {}
            _ = self.wake.notified() => {}
        }
    }
}

fn provider<T, F, Fut>(
    shared: Shared,
    key: &'static str,
    slot: fn(&mut VpnState) -> &mut Option<Provider<T>>,
    mut run: F,
) where
    T: Clone + Serialize + Send + Sync + 'static,
    F: FnMut(Shared) -> Fut + Send + 'static,
    Fut: Future<Output = Result<()>> + Send + 'static,
{
    tokio::spawn(async move {
        let mut delay = Duration::from_secs(2);
        let mut last = String::new();
        loop {
            let started = Instant::now();
            let err = match run(shared.clone()).await {
                Ok(()) => Error::Stopped(key),
                Err(e) => e,
            };
            let text = err.to_string();
            let missing = matches!(err, Error::Missing);
            if text != last && !missing {
                eprintln!("[vpn/{key}] {text}");
            }
            last = text.clone();

            shared.update(|s| *slot(s) = Some(Provider::down(missing, text)));
            if started.elapsed() > Duration::from_secs(60) {
                delay = Duration::from_secs(2);
            }
            tokio::select! {
                _ = tokio::time::sleep(delay) => {}
                _ = shared.wake.notified() => {}
            }
            delay = (delay * 2).min(Duration::from_secs(60));
        }
    });
}

pub struct Handle {
    live: watch::Sender<bool>,
    wake: Arc<Notify>,
    system: watch::Receiver<Option<Connection>>,
}

pub fn spawn(topic: Topic) -> Handle {
    let (live_tx, live) = watch::channel(false);
    let (state, _state_rx) = watch::channel(VpnState::default());
    let wake = Arc::new(Notify::new());
    let shared = Shared { state, topic, live, wake: wake.clone() };
    let (sys_tx, sys_rx) = watch::channel(None);

    provider(shared.clone(), "tailscale", |s| &mut s.tailscale, tailscale);
    provider(shared.clone(), "zerotier", |s| &mut s.zerotier, zerotier);
    provider(shared.clone(), "warp", |s| &mut s.warp, warp);
    provider(shared, "wireguard", |s| &mut s.wireguard, move |s| wireguard(s, sys_tx.clone()));

    Handle { live: live_tx, wake, system: sys_rx }
}

impl Handle {
    pub fn set_live(&self, up: bool) {
        self.live.send_replace(up);
    }

    pub async fn set_tailscale(&self, up: bool) -> Result<()> {
        let res = ts_prefs(json!({ "WantRunning": up, "WantRunningSet": true })).await;
        self.wake.notify_waiters();
        res
    }

    pub async fn set_warp(&self, up: bool) -> Result<()> {
        let res = warp_cli(&[if up { "connect" } else { "disconnect" }]).await.map(drop);
        self.wake.notify_waiters();
        res
    }

    pub async fn set_wg(&self, name: &str, up: bool) -> Result<()> {
        if name.is_empty() || !name.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-') {
            return Err(Error::InvalidInput("tunnel name"));
        }
        let conn = self.system.borrow().clone().ok_or(Error::Unavailable("systemd"))?;
        let manager = ManagerProxy::new(&conn).await?;
        let unit = format!("{WG_PREFIX}{name}{WG_SUFFIX}");

        let res = if up { manager.start_unit(&unit, "replace").await } else { manager.stop_unit(&unit, "replace").await };
        self.wake.notify_waiters();
        res?;
        Ok(())
    }
}

async fn send_request<S>(stream: S, req: Request<Full<Bytes>>) -> Result<hyper::Response<hyper::body::Incoming>>
where
    S: AsyncRead + AsyncWrite + Unpin + Send + 'static,
{
    let (mut sender, conn) = http1::handshake(TokioIo::new(stream)).await?;
    tokio::spawn(async move {
        let _ = conn.await;
    });
    Ok(sender.send_request(req).await?)
}

async fn http_exchange<S>(stream: S, req: Request<Full<Bytes>>) -> Result<(u16, Bytes)>
where
    S: AsyncRead + AsyncWrite + Unpin + Send + 'static,
{
    tokio::time::timeout(IO_TIMEOUT, async {
        let resp = send_request(stream, req).await?;
        let code = resp.status().as_u16();
        let body = resp.into_body().collect().await?.to_bytes();
        Ok((code, body))
    })
    .await
    .map_err(|_| Error::Timeout)?
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
struct TsStatus {
    backend_state: String,
    #[serde(rename = "Self")]
    self_node: TsNode,
    current_tailnet: TsTailnet,
    #[serde(rename = "AuthURL")]
    auth_url: String,
    peer: HashMap<String, TsNode>,
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
struct TsTailnet {
    name: String,
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
struct TsNode {
    #[serde(rename = "ID")]
    id: String,
    #[serde(rename = "DNSName")]
    dns_name: String,
    host_name: String,
    #[serde(rename = "TailscaleIPs")]
    tailscale_ips: Vec<String>,
    #[serde(rename = "OS")]
    os: String,
    online: bool,
    last_seen: String,
    exit_node: bool,
    exit_node_option: bool,
}

impl TsNode {

    fn short_name(&self) -> String {
        match self.dns_name.split('.').next() {
            Some(label) if !label.is_empty() => label.to_string(),
            _ => self.host_name.clone(),
        }
    }

    fn first_ip(&self) -> String {
        self.tailscale_ips.first().cloned().unwrap_or_default()
    }
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct TsPeerSnapshot {
    id: String,
    name: String,
    dns: String,
    ip: String,
    os: String,
    online: bool,
    last_seen: String,
    exit_node: bool,
    exit_node_option: bool,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct TsSnapshot {
    available: bool,
    state: String,
    name: String,
    ip: String,
    tailnet: String,
    auth_url: String,
    peers: Vec<TsPeerSnapshot>,
}

fn ts_snapshot(status: TsStatus) -> TsSnapshot {
    let mut peers: Vec<TsPeerSnapshot> = status
        .peer
        .into_values()
        .map(|p| {

            let last_seen = if p.last_seen.starts_with("0001-") { String::new() } else { p.last_seen.clone() };
            TsPeerSnapshot {
                name: p.short_name(),
                dns: p.dns_name.trim_end_matches('.').to_string(),
                ip: p.first_ip(),
                id: p.id,
                os: p.os,
                online: p.online,
                last_seen,
                exit_node: p.exit_node,
                exit_node_option: p.exit_node_option,
            }
        })
        .collect();
    peers.sort_by(|a, b| (!a.online, &a.name).cmp(&(!b.online, &b.name)));
    TsSnapshot {
        available: true,
        state: status.backend_state,
        name: status.self_node.short_name(),
        ip: status.self_node.first_ip(),
        tailnet: status.current_tailnet.name,
        auth_url: status.auth_url,
        peers,
    }
}

async fn ts_call(method: Method, path: &str, body: Option<Vec<u8>>) -> Result<Bytes> {
    let stream = UnixStream::connect(TS_SOCKET).await.ctx("tailscaled is not running")?;
    let mut builder = Request::builder().method(method).uri(path).header("Host", TS_HOST).header("Sec-Tailscale", "localapi");
    let payload = match body {
        Some(b) => {
            builder = builder.header("Content-Type", "application/json");
            Full::new(Bytes::from(b))
        }
        None => Full::new(Bytes::new()),
    };
    let req = builder.body(payload)?;
    match http_exchange(stream, req).await? {
        (200..=299, body) => Ok(body),
        (code, body) => Err(Error::http(code, &body)),
    }
}

async fn ts_prefs(patch: Value) -> Result<()> {
    ts_call(Method::PATCH, "/localapi/v0/prefs", Some(serde_json::to_vec(&patch)?)).await.map(drop)
}

async fn tailscale(shared: Shared) -> Result<()> {
    if !in_path("tailscale") && !std::path::Path::new(TS_SOCKET).exists() {
        return Err(Error::Missing);
    }
    let stream = UnixStream::connect(TS_SOCKET).await.ctx("tailscaled is not running")?;
    let mask = (IpnWatchOpt::INITIAL_STATE | IpnWatchOpt::NO_PRIVATE_KEYS).bits();
    let req = Request::builder()
        .method(Method::GET)
        .uri(format!("/localapi/v0/watch-ipn-bus?mask={mask}"))
        .header("Host", TS_HOST)
        .header("Sec-Tailscale", "localapi")
        .body(Full::new(Bytes::new()))?;
    let resp = tokio::time::timeout(IO_TIMEOUT, send_request(stream, req)).await.map_err(|_| Error::Timeout)??;
    if !resp.status().is_success() {
        return Err(Error::HttpStatus(resp.status().as_u16()));
    }
    let mut bus = resp.into_body();

    loop {
        let raw = ts_call(Method::GET, "/localapi/v0/status", None).await?;
        let parsed: TsStatus = serde_json::from_slice(&raw).ctx("status JSON")?;
        shared.update(|s| s.tailscale = Some(Provider::Ready(ts_snapshot(parsed))));
        tokio::select! {
            frame = bus.frame() => {
                frame.ok_or(Error::StreamEnded("tailscaled IPN bus"))??;

                while let Ok(frame) = tokio::time::timeout(Duration::from_millis(300), bus.frame()).await {
                    frame.ok_or(Error::StreamEnded("tailscaled IPN bus"))??;
                }
            }

            _ = shared.tick() => {}
        }
    }
}

#[derive(Default, Deserialize)]
#[serde(default)]
struct ZtStatus {
    address: String,
    online: bool,
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct ZtNetwork {
    id: String,
    name: String,
    status: String,
    port_device_name: String,
    assigned_addresses: Vec<String>,
}

#[derive(Clone, Serialize)]
struct ZtNetworkSnapshot {
    id: String,
    name: String,
    status: String,
    device: String,
    addresses: Vec<String>,
}

#[derive(Clone, Serialize)]
struct ZtSnapshot {
    available: bool,
    address: String,
    online: bool,
    networks: Vec<ZtNetworkSnapshot>,
}

fn zt_snapshot(status: ZtStatus, networks: Vec<ZtNetwork>) -> ZtSnapshot {
    let mut list: Vec<ZtNetworkSnapshot> = networks
        .into_iter()
        .map(|n| ZtNetworkSnapshot {
            id: n.id,
            name: n.name,
            status: n.status,
            device: n.port_device_name,
            addresses: n.assigned_addresses,
        })
        .collect();
    list.sort_by_key(|n| n.name.to_lowercase());
    ZtSnapshot { available: true, address: status.address, online: status.online, networks: list }
}

fn zt_token() -> Result<String> {
    let path = dirs::home_dir().ok_or(Error::Unavailable("HOME"))?.join(".zeroTierOneAuthToken");
    let token = std::fs::read_to_string(&path).with_ctx(|| format!("no API token in {}", path.display()))?;
    Ok(token.trim().to_string())
}

async fn zt_get<T: for<'de> Deserialize<'de>>(path: &str) -> Result<T> {
    let token = zt_token()?;
    let stream = TcpStream::connect(ZT_ADDR).await.ctx("zerotier-one is not running")?;
    let req = Request::builder()
        .method(Method::GET)
        .uri(path)
        .header("Host", ZT_ADDR)
        .header("X-ZT1-Auth", token)
        .body(Full::new(Bytes::new()))?;
    match http_exchange(stream, req).await? {
        (200..=299, body) => serde_json::from_slice(&body).ctx("ZeroTier JSON"),
        (401, _) => Err(Error::Message("ZeroTier rejected the API token".into())),
        (code, body) => Err(Error::http(code, &body)),
    }
}

async fn zerotier(shared: Shared) -> Result<()> {
    if !in_path("zerotier-cli") {
        return Err(Error::Missing);
    }
    loop {
        let status: ZtStatus = zt_get("/status").await?;
        let networks: Vec<ZtNetwork> = zt_get("/network").await?;
        shared.update(|s| s.zerotier = Some(Provider::Ready(zt_snapshot(status, networks))));
        shared.tick().await;
    }
}

#[derive(Default, Deserialize)]
#[serde(default)]
struct WarpStatus {
    status: String,
    reason: String,
}

#[derive(Default, Deserialize)]
#[serde(default)]
struct WarpSettingsEnvelope {
    settings: WarpSettings,
}

#[derive(Default, Deserialize)]
#[serde(default)]
struct WarpSettings {
    operation_mode: String,
}

#[derive(Clone, Serialize)]
struct WarpSnapshot {
    available: bool,
    status: String,
    reason: String,
    mode: String,
}

async fn warp_cli(args: &[&str]) -> Result<Value> {
    let out = tokio::time::timeout(IO_TIMEOUT, tokio::process::Command::new("warp-cli").arg("-j").args(args).kill_on_drop(true).output())
        .await
        .map_err(|_| Error::Timeout)?
        .ctx("warp-cli is not installed")?;
    let text = String::from_utf8_lossy(&out.stdout);
    let value = serde_json::from_str(&text).unwrap_or(Value::Null);
    if !out.status.success() {
        let err = String::from_utf8_lossy(&out.stderr);
        let msg = value["error"].as_str().map(str::to_string).unwrap_or_else(|| format!("{} {}", text.trim(), err.trim()));
        return Err(Error::Message(msg.trim().to_string()));
    }
    Ok(value)
}

const WARP_SOCKET: &str = "/run/cloudflare-warp/warp_service";

fn in_path(program: &str) -> bool {
    std::env::var_os("PATH").is_some_and(|paths| std::env::split_paths(&paths).any(|dir| dir.join(program).is_file()))
}

async fn warp(shared: Shared) -> Result<()> {
    if !in_path("warp-cli") {
        return Err(Error::Missing);
    }
    let mut mode = String::new();
    loop {

        if !std::path::Path::new(WARP_SOCKET).exists() {
            let snap = WarpSnapshot {
                available: true,
                status: "Disconnected".into(),
                reason: "service stopped".into(),
                mode: mode.clone(),
            };
            shared.update(|s| s.warp = Some(Provider::Ready(snap)));
            shared.tick().await;
            continue;
        }
        if mode.is_empty() {
            let env: WarpSettingsEnvelope = serde_json::from_value(warp_cli(&["settings"]).await?).unwrap_or_default();
            mode = env.settings.operation_mode;
        }
        let status: WarpStatus = serde_json::from_value(warp_cli(&["status"]).await?).unwrap_or_default();
        let snap = WarpSnapshot {
            available: true,

            status: status.status,
            reason: status.reason,
            mode: mode.clone(),
        };
        shared.update(|s| s.warp = Some(Provider::Ready(snap)));
        shared.tick().await;
    }
}

#[proxy(interface = "org.freedesktop.systemd1.Manager", default_service = "org.freedesktop.systemd1", default_path = "/org/freedesktop/systemd1")]
trait Manager {
    fn subscribe(&self) -> zbus::Result<()>;
    fn list_unit_files_by_patterns(&self, states: &[&str], patterns: &[&str]) -> zbus::Result<Vec<(String, String)>>;
    fn load_unit(&self, name: &str) -> zbus::Result<OwnedObjectPath>;

    #[zbus(allow_interactive_auth)]
    fn start_unit(&self, name: &str, mode: &str) -> zbus::Result<OwnedObjectPath>;
    #[zbus(allow_interactive_auth)]
    fn stop_unit(&self, name: &str, mode: &str) -> zbus::Result<OwnedObjectPath>;
}

#[proxy(interface = "org.freedesktop.systemd1.Unit", default_service = "org.freedesktop.systemd1")]
trait Unit {
    #[zbus(property)]
    fn active_state(&self) -> zbus::Result<String>;
}

#[derive(Clone, Serialize)]
struct WgTunnel {
    name: String,
    state: String,
    up: bool,
    addresses: Vec<String>,
    rx: u64,
    tx: u64,
}

#[derive(Clone, Serialize)]
struct WgSnapshot {
    available: bool,
    tunnels: Vec<WgTunnel>,
}

fn wg_name(unit_path: &str) -> Option<&str> {
    unit_path.rsplit('/').next()?.strip_prefix(WG_PREFIX)?.strip_suffix(WG_SUFFIX).filter(|n| !n.is_empty())
}

async fn wireguard(shared: Shared, slot: watch::Sender<Option<Connection>>) -> Result<()> {
    let conn = Connection::system().await.ctx("system bus")?;
    let manager = ManagerProxy::new(&conn).await?;

    manager.subscribe().await?;
    let rule = MatchRule::builder()
        .msg_type(zbus::message::Type::Signal)
        .interface("org.freedesktop.DBus.Properties")
        .member("PropertiesChanged")
        .path_namespace("/org/freedesktop/systemd1/unit")
        .arg(0, "org.freedesktop.systemd1.Unit")
        .build()?;
    let mut signals = MessageStream::for_match_rule(rule, &conn, None).await?;
    let mut networks = sysinfo::Networks::new_with_refreshed_list()?;
    slot.send_replace(Some(conn.clone()));

    let result: Result<()> = async {
        loop {
            let mut names: Vec<String> = manager
                .list_unit_files_by_patterns(&[], &[&format!("{WG_PREFIX}*{WG_SUFFIX}")])
                .await?
                .into_iter()
                .filter_map(|(path, _)| wg_name(&path).map(str::to_string))
                .collect();
            names.sort();
            names.dedup();

            networks.refresh(true);
            let mut paths = HashSet::new();
            let mut tunnels = Vec::new();
            for name in &names {
                let path = manager.load_unit(&format!("{WG_PREFIX}{name}{WG_SUFFIX}")).await?;
                let unit = UnitProxy::builder(&conn).path(path.clone()).cache_properties(zbus::proxy::CacheProperties::No).build().await?;

                let state = unit.active_state().await.unwrap_or_default();
                paths.insert(path);
                let iface = networks.get(OsStr::new(name));
                let up = iface.is_some();
                tunnels.push(WgTunnel {
                    name: name.clone(),
                    state,
                    up,
                    addresses: if up { addresses(name) } else { Vec::new() },
                    rx: iface.map(|n| n.total_received()).unwrap_or(0),
                    tx: iface.map(|n| n.total_transmitted()).unwrap_or(0),
                });
            }
            shared.update(|s| s.wireguard = Some(Provider::Ready(WgSnapshot { available: true, tunnels })));

            let changed = async {
                while let Some(msg) = signals.next().await {
                    let msg = msg?;
                    if msg.header().path().is_some_and(|p| paths.iter().any(|q| q.as_str() == p.as_str())) {
                        return Ok(());
                    }
                }
                Err(Error::StreamEnded("D-Bus"))
            };
            tokio::select! {
                r = changed => r?,
                _ = shared.tick() => {}
            }
        }
    }
    .await;
    slot.send_replace(None);
    result
}

fn addresses(iface: &str) -> Vec<String> {
    let Ok(addrs) = if_addrs::get_if_addrs() else {
        return Vec::new();
    };
    addrs
        .into_iter()
        .filter(|a| a.name == iface)
        .filter_map(|a| match a.addr {
            if_addrs::IfAddr::V4(v4) => Some(format!("{}/{}", v4.ip, v4.netmask.to_bits().count_ones())),
            if_addrs::IfAddr::V6(v6) => {
                if v6.ip.segments()[0] & 0xffc0 == 0xfe80 {
                    return None;
                }
                Some(format!("{}/{}", v6.ip, v6.netmask.to_bits().count_ones()))
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_http_errors() {
        assert_eq!(Error::http(403, b"nope\n").to_string(), "nope");
        assert_eq!(Error::http(500, b"").to_string(), "HTTP 500");
    }

    #[test]
    fn unit_names() {
        assert_eq!(wg_name("/etc/systemd/system/wg-quick-wg-uwa.service"), Some("wg-uwa"));
        assert_eq!(wg_name("/etc/systemd/system/wg-quick-.service"), None);
        assert_eq!(wg_name("/etc/systemd/system/other.service"), None);
    }

    #[test]
    fn tailscale_snapshot() {
        let status: TsStatus = serde_json::from_value(json!({
            "BackendState": "Running",
            "Self": { "DNSName": "al-1.tail.ts.net.", "HostName": "al", "TailscaleIPs": ["100.1.1.1", "fd7a::1"] },
            "CurrentTailnet": { "Name": "me@example.com" },
            "Peer": {
                "k1": { "ID": "b", "DNSName": "zz.tail.ts.net.", "Online": true, "LastSeen": "0001-01-01T00:00:00Z", "TailscaleIPs": ["100.2.2.2"] },
                "k2": { "ID": "a", "DNSName": "", "HostName": "old", "Online": false, "LastSeen": "2025-10-27T09:12:12Z" },
            }
        }))
        .unwrap();
        let snap = serde_json::to_value(ts_snapshot(status)).unwrap();
        assert_eq!(snap["name"], "al-1");
        assert_eq!(snap["ip"], "100.1.1.1");
        assert_eq!(snap["tailnet"], "me@example.com");

        assert_eq!(snap["peers"][0]["name"], "zz");
        assert_eq!(snap["peers"][0]["lastSeen"], "");
        assert_eq!(snap["peers"][0]["dns"], "zz.tail.ts.net");
        assert_eq!(snap["peers"][1]["name"], "old");
        assert_eq!(snap["peers"][1]["lastSeen"], "2025-10-27T09:12:12Z");
    }

    #[test]
    fn zerotier_snapshot() {
        let status: ZtStatus = serde_json::from_value(json!({ "address": "abc", "online": true })).unwrap();
        let networks: Vec<ZtNetwork> = serde_json::from_value(json!([
            { "id": "2", "name": "beta", "status": "OK", "portDeviceName": "zt2", "assignedAddresses": ["10.0.0.2/24"] },
            { "id": "1", "name": "Alpha", "status": "ACCESS_DENIED", "portDeviceName": "zt1" },
        ]))
        .unwrap();
        let snap = serde_json::to_value(zt_snapshot(status, networks)).unwrap();
        assert_eq!(snap["networks"][0]["name"], "Alpha");
        assert_eq!(snap["networks"][0]["addresses"], json!([]));
        assert_eq!(snap["networks"][1]["addresses"][0], "10.0.0.2/24");
    }
}
