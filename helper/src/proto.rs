use std::collections::HashMap;
use std::future::Future;
use std::sync::Arc;
use std::time::{Duration, Instant};

use futures_util::{Stream, StreamExt};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use tokio::io::AsyncWriteExt;
use tokio::sync::{mpsc, watch};

use crate::error::{Error, Result};
#[cfg(feature = "libvirt")]
use crate::libvirt;
use crate::{config, docker, notify, units};

pub const VERSION: u32 = 1;

#[derive(Debug, Serialize, PartialEq)]
#[serde(tag = "t", rename_all = "lowercase")]
pub enum Msg {
    Hello {
        version: u32,
        topics: &'static [&'static str],
    },

    State { topic: &'static str, data: Value },

    Reply {
        id: u64,
        ok: bool,
        #[serde(skip_serializing_if = "Option::is_none")]
        error: Option<String>,
        #[serde(skip_serializing_if = "Value::is_null")]
        data: Value,
    },
}

#[derive(Debug, Deserialize, PartialEq)]
pub struct RawCommand {
    pub id: u64,
    pub cmd: String,
    #[serde(default)]
    pub args: Value,
}

#[derive(Debug, PartialEq)]
pub enum Command {
    Ping,
    ConfigApply(Box<config::HelperConfig>),
    NotifySend(notify::Params),
    ClipboardCopy { text: String },
    SystemMonitor,
    HyprlandWorkspace { name: String },
    BatteryRefresh,
    BatterySetLimit { value: u8 },
    DockerRefresh,
    DockerAct { id: String, verb: docker::Action },
    DockerLogs { name: String },
    NmUp { uuid: String },
    NmDown { uuid: String },
    NmSecrets { request: String, secrets: HashMap<String, String>, cancel: bool },
    UnitsRestart { name: String, scope: units::Scope },
    UnitsReset { name: String, scope: units::Scope },
    UnitsLogs { name: String, scope: units::Scope },
    VpnLive { up: bool },
    VpnTailscale { up: bool },
    VpnWarp { up: bool },
    VpnWg { name: String, up: bool },
    GfxRefresh,
    #[cfg(feature = "libvirt")]
    VmAct { name: String, verb: libvirt::Action },
    #[cfg(feature = "libvirt")]
    VmLive { on: bool },
    #[cfg(feature = "libvirt")]
    VmConsole { name: String },
}

fn parse_args<T: for<'de> Deserialize<'de>>(args: Value) -> Result<T> {
    serde_json::from_value(args).map_err(Error::InvalidArgs)
}

impl Command {
    pub fn parse(cmd: &str, args: Value) -> Result<Self> {
        #[derive(Deserialize)]
        struct CopyArgs {
            text: String,
        }
        #[derive(Deserialize)]
        struct NameArgs {
            name: String,
        }
        #[derive(Deserialize)]
        struct BatteryLimitArgs {
            value: u8,
        }
        #[derive(Deserialize)]
        struct DockerActArgs {
            id: String,
            verb: docker::Action,
        }
        #[derive(Deserialize)]
        struct UuidArgs {
            uuid: String,
        }
        #[derive(Deserialize)]
        struct SecretsArgs {
            request: String,
            #[serde(default)]
            secrets: HashMap<String, String>,
            #[serde(default)]
            cancel: bool,
        }
        #[derive(Deserialize)]
        struct UnitArgs {
            name: String,
            scope: units::Scope,
        }
        #[derive(Deserialize)]
        struct UpArgs {
            up: bool,
        }
        #[derive(Deserialize)]
        struct WgArgs {
            name: String,
            up: bool,
        }
        #[cfg(feature = "libvirt")]
        #[derive(Deserialize)]
        struct VmActArgs {
            name: String,
            verb: libvirt::Action,
        }
        #[cfg(feature = "libvirt")]
        #[derive(Deserialize)]
        struct VmLiveArgs {
            on: bool,
        }

        Ok(match cmd {
            "ping" => Self::Ping,
            "config.apply" => Self::ConfigApply(Box::new(parse_args(args)?)),
            "notify.send" => Self::NotifySend(parse_args(args)?),
            "clipboard.copy" => Self::ClipboardCopy { text: parse_args::<CopyArgs>(args)?.text },
            "system.monitor" => Self::SystemMonitor,
            "hyprland.workspace" => Self::HyprlandWorkspace { name: parse_args::<NameArgs>(args)?.name },
            "battery.refresh" => Self::BatteryRefresh,
            "battery.setLimit" => Self::BatterySetLimit { value: parse_args::<BatteryLimitArgs>(args)?.value },
            "docker.refresh" => Self::DockerRefresh,
            "docker.act" => {
                let a: DockerActArgs = parse_args(args)?;
                Self::DockerAct { id: a.id, verb: a.verb }
            }
            "docker.logs" => Self::DockerLogs { name: parse_args::<NameArgs>(args)?.name },
            "nm.up" => Self::NmUp { uuid: parse_args::<UuidArgs>(args)?.uuid },
            "nm.down" => Self::NmDown { uuid: parse_args::<UuidArgs>(args)?.uuid },
            "nm.secrets" => {
                let a: SecretsArgs = parse_args(args)?;
                Self::NmSecrets { request: a.request, secrets: a.secrets, cancel: a.cancel }
            }
            "units.restart" => {
                let a: UnitArgs = parse_args(args)?;
                Self::UnitsRestart { name: a.name, scope: a.scope }
            }
            "units.reset" => {
                let a: UnitArgs = parse_args(args)?;
                Self::UnitsReset { name: a.name, scope: a.scope }
            }
            "units.logs" => {
                let a: UnitArgs = parse_args(args)?;
                Self::UnitsLogs { name: a.name, scope: a.scope }
            }
            "vpn.live" => Self::VpnLive { up: parse_args::<UpArgs>(args)?.up },
            "vpn.tailscale" => Self::VpnTailscale { up: parse_args::<UpArgs>(args)?.up },
            "vpn.warp" => Self::VpnWarp { up: parse_args::<UpArgs>(args)?.up },
            "vpn.wg" => {
                let a: WgArgs = parse_args(args)?;
                Self::VpnWg { name: a.name, up: a.up }
            }
            "gfx.refresh" => Self::GfxRefresh,
            #[cfg(feature = "libvirt")]
            "vm.act" => {
                let a: VmActArgs = parse_args(args)?;
                Self::VmAct { name: a.name, verb: a.verb }
            }
            #[cfg(feature = "libvirt")]
            "vm.live" => Self::VmLive { on: parse_args::<VmLiveArgs>(args)?.on },
            #[cfg(feature = "libvirt")]
            "vm.console" => Self::VmConsole { name: parse_args::<NameArgs>(args)?.name },
            other => return Err(Error::UnknownCommand(other.to_string())),
        })
    }
}

pub type Reply = Result<Value>;

#[derive(Clone)]
pub struct Out(mpsc::UnboundedSender<Msg>);

impl Out {

    pub fn spawn() -> Self {
        let (tx, mut rx) = mpsc::unbounded_channel::<Msg>();
        tokio::spawn(async move {
            let mut stdout = tokio::io::stdout();
            while let Some(msg) = rx.recv().await {
                let mut line = serde_json::to_vec(&msg).expect("messages always serialize");
                line.push(b'\n');
                if stdout.write_all(&line).await.is_err() || stdout.flush().await.is_err() {
                    std::process::exit(0);
                }
            }
        });
        Out(tx)
    }

    pub fn send(&self, msg: Msg) {
        let _ = self.0.send(msg);
    }

    pub fn reply(&self, id: u64, result: Reply) {
        self.send(match result {
            Ok(data) => Msg::Reply { id, ok: true, error: None, data },
            Err(e) => Msg::Reply { id, ok: false, error: Some(e.to_string()), data: Value::Null },
        });
    }

    pub fn topic(&self, name: &'static str) -> Topic {
        let (tx, mut rx) = watch::channel(Value::Null);
        let out = self.clone();
        tokio::spawn(async move {
            let mut last = Value::Null;
            while rx.changed().await.is_ok() {
                tokio::time::sleep(Duration::from_millis(50)).await;
                let data = rx.borrow_and_update().clone();
                if data != last {
                    last = data.clone();
                    out.send(Msg::State { topic: name, data });
                }
            }
        });
        Topic(Arc::new(tx))
    }
}

#[derive(Clone)]
pub struct Topic(Arc<watch::Sender<Value>>);

impl Topic {
    pub fn set(&self, data: impl Serialize) {
        let data = serde_json::to_value(data).expect("snapshots always serialize");
        self.0.send_replace(data);
    }

    pub fn unavailable(&self, error: &Error) {
        self.set(json!({
            "available": false,
            "missing": matches!(error, Error::Missing),
            "error": error.to_string(),
        }));
    }
}

pub fn supervise<F, Fut>(name: &'static str, topic: Topic, mut run: F)
where
    F: FnMut() -> Fut + Send + 'static,
    Fut: Future<Output = Result<()>> + Send + 'static,
{
    tokio::spawn(async move {
        let mut delay = Duration::from_secs(1);
        loop {
            let started = Instant::now();
            let err = match run().await {
                Ok(()) => Error::Stopped(name),
                Err(e) => e,
            };
            let missing = matches!(err, Error::Missing);
            if !missing {
                eprintln!("[{name}] {err}; retrying in {}s", delay.as_secs());
            }
            topic.unavailable(&err);
            if started.elapsed() > Duration::from_secs(60) {
                delay = Duration::from_secs(1);
            }
            let wait = if missing { Duration::from_secs(30) } else { delay };
            tokio::time::sleep(wait).await;
            if !missing {
                delay = (delay * 2).min(Duration::from_secs(30));
            }
        }
    });
}

pub async fn settle<S, T, E>(stream: &mut S, quiet: Duration, label: &'static str) -> Result<()>
where
    S: Stream<Item = std::result::Result<T, E>> + Unpin,
    E: Into<Error>,
{
    while let Ok(item) = tokio::time::timeout(quiet, stream.next()).await {
        item.ok_or(Error::StreamEnded(label))?.map_err(Into::into)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn serializes_messages() {
        let hello = Msg::Hello { version: 1, topics: &["camera"] };
        assert_eq!(serde_json::to_string(&hello).unwrap(), r#"{"t":"hello","version":1,"topics":["camera"]}"#);

        let state = Msg::State { topic: "docker", data: json!({"available": true}) };
        assert_eq!(serde_json::to_string(&state).unwrap(), r#"{"t":"state","topic":"docker","data":{"available":true}}"#);

        let ok = Msg::Reply { id: 7, ok: true, error: None, data: Value::Null };
        assert_eq!(serde_json::to_string(&ok).unwrap(), r#"{"t":"reply","id":7,"ok":true}"#);

        let err = Msg::Reply { id: 7, ok: false, error: Some("boom".into()), data: Value::Null };
        assert_eq!(serde_json::to_string(&err).unwrap(), r#"{"t":"reply","id":7,"ok":false,"error":"boom"}"#);
    }

    #[test]
    fn parses_commands() {
        let raw: RawCommand = serde_json::from_str(r#"{"id":1,"cmd":"ping"}"#).unwrap();
        assert_eq!(Command::parse(&raw.cmd, raw.args).unwrap(), Command::Ping);

        let raw: RawCommand = serde_json::from_str(r#"{"id":2,"cmd":"nm.up","args":{"uuid":"u"}}"#).unwrap();
        assert_eq!(Command::parse(&raw.cmd, raw.args).unwrap(), Command::NmUp { uuid: "u".into() });

        let raw: RawCommand = serde_json::from_str(r#"{"id":3,"cmd":"docker.act","args":{"id":"c1","verb":"restart"}}"#).unwrap();
        assert_eq!(Command::parse(&raw.cmd, raw.args).unwrap(), Command::DockerAct { id: "c1".into(), verb: docker::Action::Restart });

        let raw: RawCommand = serde_json::from_str(r#"{"id":4,"cmd":"docker.logs","args":{"name":"web"}}"#).unwrap();
        assert_eq!(Command::parse(&raw.cmd, raw.args).unwrap(), Command::DockerLogs { name: "web".into() });

        let raw: RawCommand = serde_json::from_str(r#"{"id":5,"cmd":"notify.send","args":{"app":"Battery","summary":"Low","urgency":"critical"}}"#).unwrap();
        assert_eq!(
            Command::parse(&raw.cmd, raw.args).unwrap(),
            Command::NotifySend(notify::Params {
                app: "Battery".into(),
                summary: "Low".into(),
                body: String::new(),
                icon: String::new(),
                urgency: notify::Urgency::Critical,
                timeout_ms: -1,
            })
        );

        assert!(matches!(Command::parse("nope", Value::Null), Err(Error::UnknownCommand(_))));
        assert!(matches!(Command::parse("docker.act", json!({"id":"c1","verb":"nuke"})), Err(Error::InvalidArgs(_))));
    }
}
