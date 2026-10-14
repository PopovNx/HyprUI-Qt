use std::collections::HashMap;
use std::time::Duration;

use bitflags::bitflags;
use futures_util::{StreamExt, stream};
use serde::Serialize;
use serde_json::{Value, json};
use tokio::sync::watch;
use zbus::proxy::CacheProperties;
use zbus::{Connection, MatchRule, MessageStream, ObjectPath, OwnedObjectPath, OwnedVariant, proxy};

use crate::error::{Error, Result, ResultExt};
use crate::nm_agent::{self, Agent, Answer, Prompts};
use crate::proto::{Reply, Topic};

const NM_PATH: &str = "/org/freedesktop/NetworkManager";

#[proxy(interface = "org.freedesktop.NetworkManager", default_service = "org.freedesktop.NetworkManager", default_path = "/org/freedesktop/NetworkManager")]
trait NetworkManager {
    fn activate_connection(&self, connection: &ObjectPath<'_>, device: &ObjectPath<'_>, specific_object: &ObjectPath<'_>) -> zbus::Result<OwnedObjectPath>;
    fn deactivate_connection(&self, active_connection: &ObjectPath<'_>) -> zbus::Result<()>;
    #[zbus(property)]
    fn active_connections(&self) -> zbus::Result<Vec<OwnedObjectPath>>;
}

#[proxy(interface = "org.freedesktop.NetworkManager.Settings", default_service = "org.freedesktop.NetworkManager", default_path = "/org/freedesktop/NetworkManager/Settings")]
trait Settings {
    fn list_connections(&self) -> zbus::Result<Vec<OwnedObjectPath>>;
    fn get_connection_by_uuid(&self, uuid: &str) -> zbus::Result<OwnedObjectPath>;
}

#[proxy(interface = "org.freedesktop.NetworkManager.Settings.Connection", default_service = "org.freedesktop.NetworkManager")]
trait SettingsConnection {
    fn get_settings(&self) -> zbus::Result<HashMap<String, HashMap<String, OwnedVariant>>>;

    #[zbus(property)]
    fn flags(&self) -> zbus::Result<u32>;
}

bitflags! {

    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    struct ConnectionFlags: u32 {

        const EXTERNAL = 0x8;
    }
}

type Entry = (String, String, &'static str, bool);

#[proxy(interface = "org.freedesktop.NetworkManager.Connection.Active", default_service = "org.freedesktop.NetworkManager")]
trait Active {
    #[zbus(property)]
    fn connection(&self) -> zbus::Result<OwnedObjectPath>;
    #[zbus(property)]
    fn uuid(&self) -> zbus::Result<String>;
    #[zbus(property)]
    fn state(&self) -> zbus::Result<u32>;
    #[zbus(property)]
    fn devices(&self) -> zbus::Result<Vec<OwnedObjectPath>>;
}

#[proxy(interface = "org.freedesktop.NetworkManager.Device", default_service = "org.freedesktop.NetworkManager")]
trait Device {
    #[zbus(property)]
    fn interface(&self) -> zbus::Result<String>;
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ActiveState {
    Activating,
    Activated,
    Deactivating,
    Deactivated,
    Unknown,
}

impl From<u32> for ActiveState {
    fn from(raw: u32) -> Self {
        match raw {
            1 => Self::Activating,
            2 => Self::Activated,
            3 => Self::Deactivating,
            4 => Self::Deactivated,
            _ => Self::Unknown,
        }
    }
}

impl ActiveState {
    fn as_str(self) -> &'static str {
        match self {
            Self::Activating => "activating",
            Self::Activated => "activated",
            Self::Deactivating => "deactivating",
            Self::Deactivated => "deactivated",
            Self::Unknown => "unknown",
        }
    }
}

pub fn reason_text(reason: u32) -> &'static str {
    match reason {
        2 => "disconnected by user",
        3 => "device disconnected",
        4 => "VPN service stopped",
        5 => "invalid IP configuration",
        6 => "timeout",
        7 => "VPN service timeout",
        8 => "VPN service failed to start",
        9 => "no secrets",
        10 => "login failed",
        11 => "profile removed",
        12 => "dependency failed",
        13 => "device error",
        14 => "device removed",
        _ => "unknown reason",
    }
}

fn type_label(nm_type: &str) -> Option<&'static str> {
    Some(match nm_type {
        "802-3-ethernet" => "Ethernet",
        "wireguard" => "WireGuard",
        "vpn" => "VPN",
        "tun" => "Tunnel",
        _ => return None,
    })
}

#[derive(Debug, Clone, Serialize)]
struct Profile {
    uuid: String,
    name: String,
    #[serde(rename = "type")]
    kind: &'static str,
    device: String,
    state: &'static str,
    external: bool,
}

#[derive(Serialize)]
struct Snapshot<'a> {
    available: bool,
    profiles: &'a [Profile],
}

#[derive(Clone)]
pub struct Handle {
    conn: watch::Receiver<Option<Connection>>,
    prompts: Prompts,
}

pub fn spawn(topic: Topic, secrets: Topic) -> Handle {
    let (conn_tx, conn_rx) = watch::channel(None);
    let prompts = Prompts::new(secrets);
    let handle = Handle { conn: conn_rx, prompts: prompts.clone() };
    crate::proto::supervise("nm", topic.clone(), move || run(topic.clone(), conn_tx.clone(), prompts.clone()));
    handle
}

fn signal_rule(interface: &'static str, member: Option<&'static str>, path: Option<&'static str>) -> zbus::Result<MatchRule<'static>> {
    let mut b = MatchRule::builder().msg_type(zbus::message::Type::Signal).interface(interface);
    if let Some(m) = member {
        b = b.member(m);
    }
    if let Some(p) = path {
        b = b.path(p);
    }
    b.build()
}

async fn run(topic: Topic, conn_slot: watch::Sender<Option<Connection>>, prompts: Prompts) -> Result<()> {
    let conn = Connection::system().await.ctx("system bus")?;
    let rules = [

        signal_rule("org.freedesktop.NetworkManager.Settings", None, None)?,

        signal_rule("org.freedesktop.NetworkManager.Settings.Connection", None, None)?,
        signal_rule("org.freedesktop.NetworkManager.Connection.Active", Some("StateChanged"), None)?,

        signal_rule("org.freedesktop.DBus.Properties", Some("PropertiesChanged"), Some(NM_PATH))?,

        MatchRule::builder()
            .msg_type(zbus::message::Type::Signal)
            .interface("org.freedesktop.DBus")
            .member("NameOwnerChanged")
            .arg(0, "org.freedesktop.NetworkManager")
            .build()?,
    ];
    let mut streams = Vec::new();
    for rule in rules {
        streams.push(MessageStream::for_match_rule(rule, &conn, None).await?);
    }
    let mut signals = stream::select_all(streams);

    conn.object_server().at(nm_agent::PATH, Agent(prompts.clone())).await?;

    if let Err(e) = nm_agent::register(&conn).await {
        eprintln!("[nm] secret agent not registered: {}", Error::from(e));
    }
    conn_slot.send_replace(Some(conn.clone()));
    let result: Result<()> = async {

        let mut cache: HashMap<OwnedObjectPath, Option<Entry>> = HashMap::new();
        loop {
            let profiles = snapshot(&conn, &mut cache).await?;
            topic.set(Snapshot { available: true, profiles: &profiles });

            let mut next = signals.next().await;
            loop {
                let msg = next.ok_or(Error::StreamEnded("D-Bus"))??;
                let header = msg.header();
                let member = header.member().map(|m| m.as_str()).unwrap_or_default();
                match member {
                    "Updated" | "Removed" => {
                        if let Some(p) = header.path() {
                            cache.remove(&OwnedObjectPath::from(p.to_owned()));
                        }
                    }
                    "NameOwnerChanged" => return Err(Error::Restarted("NetworkManager")),
                    "ConnectionRemoved" => {
                        if let Ok(p) = msg.body().deserialize::<OwnedObjectPath>() {
                            cache.remove(&p);
                        }
                    }
                    _ => {}
                }

                match tokio::time::timeout(Duration::from_millis(100), signals.next()).await {
                    Ok(n) => next = n,
                    Err(_) => break,
                }
            }
        }
    }
    .await;
    conn_slot.send_replace(None);

    prompts.clear();
    result
}

async fn snapshot(conn: &Connection, cache: &mut HashMap<OwnedObjectPath, Option<Entry>>) -> Result<Vec<Profile>> {
    let paths = SettingsProxy::new(conn).await?.list_connections().await?;
    cache.retain(|p, _| paths.contains(p));
    for path in paths {
        if cache.contains_key(&path) {
            continue;
        }
        let proxy = SettingsConnectionProxy::builder(conn).path(path.clone()).cache_properties(CacheProperties::No).build().await?;
        let settings = match proxy.get_settings().await {
            Ok(s) => s,
            Err(e) => {

                eprintln!("[nm] settings of {}: {e}", path.as_str());
                continue;
            }
        };
        let get = |key: &str| -> Option<String> {
            settings.get("connection")?.get(key).and_then(|v| String::try_from(v.clone()).ok())
        };
        let entry = match (get("uuid"), get("id"), get("type").as_deref().and_then(type_label)) {
            (Some(uuid), Some(name), Some(kind)) => {
                let flags = ConnectionFlags::from_bits_truncate(proxy.flags().await.unwrap_or(0));
                Some((uuid, name, kind, flags.contains(ConnectionFlags::EXTERNAL)))
            }
            _ => None,
        };
        cache.insert(path, entry);
    }

    let mut active: HashMap<String, (ActiveState, String)> = HashMap::new();
    for path in NetworkManagerProxy::new(conn).await?.active_connections().await? {
        let Ok(ac) = ActiveProxy::builder(conn).path(path).cache_properties(CacheProperties::No).build().await else { continue };
        let (Ok(uuid), Ok(state)) = (ac.uuid().await, ac.state().await) else { continue };
        let mut device = String::new();
        if let Some(dev) = ac.devices().await.unwrap_or_default().into_iter().next()
            && let Ok(d) = DeviceProxy::builder(conn).path(dev).cache_properties(CacheProperties::No).build().await
        {
            device = d.interface().await.unwrap_or_default();
        }
        active.insert(uuid, (ActiveState::from(state), device));
    }

    let mut profiles: Vec<Profile> = cache
        .values()
        .flatten()
        .map(|(uuid, name, kind, external)| {
            let (state, device) = active.get(uuid).cloned().unwrap_or((ActiveState::Deactivated, String::new()));
            Profile { uuid: uuid.clone(), name: name.clone(), kind, device, state: state.as_str(), external: *external }
        })
        .collect();
    profiles.sort_by(|a, b| (b.state == "activated").cmp(&(a.state == "activated")).then_with(|| a.name.cmp(&b.name)));
    Ok(profiles)
}

impl Handle {
    fn conn(&self) -> Result<Connection> {
        self.conn.borrow().clone().ok_or(Error::Unavailable("NetworkManager"))
    }

    pub fn secrets(&self, request: &str, secrets: HashMap<String, String>, cancel: bool) -> Result<()> {
        let answer = if cancel { Answer::Cancel } else { Answer::Secrets(secrets) };
        self.prompts.answer(request, answer)
    }

    pub async fn up(&self, uuid: &str) -> Reply {
        let conn = self.conn()?;
        let profile = SettingsProxy::new(&conn).await?.get_connection_by_uuid(uuid).await?;

        let rule = signal_rule("org.freedesktop.NetworkManager.Connection.Active", Some("StateChanged"), None)?;
        let mut changes = MessageStream::for_match_rule(rule, &conn, None).await?;
        let root = ObjectPath::try_from("/")?;
        let active = NetworkManagerProxy::new(&conn).await?.activate_connection(&profile, &root, &root).await?;

        let wait = async {
            while let Some(msg) = changes.next().await {
                let msg = msg?;
                if msg.header().path().map(|p| p.as_str()) != Some(active.as_str()) {
                    continue;
                }
                let (state, reason): (u32, u32) = msg.body().deserialize()?;
                match ActiveState::from(state) {
                    ActiveState::Activated => return Ok(json!({ "state": "activated" })),
                    ActiveState::Deactivated => return Err(Error::Message(reason_text(reason).to_string())),
                    _ => {}
                }
            }
            Err(Error::Unavailable("NetworkManager"))
        };

        tokio::time::timeout(Duration::from_secs(180), wait).await.map_err(|_| Error::Timeout)?
    }

    pub async fn down(&self, uuid: &str) -> Reply {
        let conn = self.conn()?;
        let profile = SettingsProxy::new(&conn).await?.get_connection_by_uuid(uuid).await?;
        let settings = SettingsConnectionProxy::builder(&conn).path(profile).cache_properties(CacheProperties::No).build().await?;
        if ConnectionFlags::from_bits_truncate(settings.flags().await.unwrap_or(0)).contains(ConnectionFlags::EXTERNAL) {
            return Err(Error::ExternalManaged);
        }
        let nm = NetworkManagerProxy::new(&conn).await?;
        for path in nm.active_connections().await? {
            let ac = ActiveProxy::builder(&conn).path(path.clone()).cache_properties(CacheProperties::No).build().await?;
            if ac.uuid().await.ok().as_deref() == Some(uuid) {
                nm.deactivate_connection(&path).await?;
                return Ok(Value::Null);
            }
        }
        Err(Error::NotActive)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names() {
        assert_eq!(ActiveState::from(1).as_str(), "activating");
        assert_eq!(reason_text(9), "no secrets");
        assert_eq!(type_label("wireguard"), Some("WireGuard"));
        assert_eq!(type_label("802-11-wireless"), None);
    }
}
