use std::collections::BTreeSet;
use std::path::{Path, PathBuf};
use std::time::Duration;

use futures_util::{StreamExt, stream};
use serde::Serialize;
use tokio::sync::watch;
use zbus::{Connection, MatchRule, MessageStream, proxy};

use crate::error::{Error, Result, ResultExt};
use crate::proto::{Topic, settle};

const NAME: &str = "org.supergfxctl.Daemon";

#[proxy(interface = "org.supergfxctl.Daemon", default_service = "org.supergfxctl.Daemon", default_path = "/org/supergfxctl/Gfx")]
trait Daemon {
    fn mode(&self) -> zbus::Result<u32>;
    fn pending_mode(&self) -> zbus::Result<u32>;
    fn pending_user_action(&self) -> zbus::Result<u32>;
    fn vendor(&self) -> zbus::Result<String>;
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum GfxMode {
    Hybrid,
    Integrated,
    NvidiaNoModeset,
    Vfio,
    AsusEgpu,
    AsusMuxDgpu,
    Unknown,
}

impl From<u32> for GfxMode {
    fn from(m: u32) -> Self {
        match m {
            0 => Self::Hybrid,
            1 => Self::Integrated,
            2 => Self::NvidiaNoModeset,
            3 => Self::Vfio,
            4 => Self::AsusEgpu,
            5 => Self::AsusMuxDgpu,
            _ => Self::Unknown,
        }
    }
}

impl GfxMode {
    fn as_str(self) -> &'static str {
        match self {
            Self::Hybrid => "Hybrid",
            Self::Integrated => "Integrated",
            Self::NvidiaNoModeset => "NvidiaNoModeset",
            Self::Vfio => "Vfio",
            Self::AsusEgpu => "AsusEgpu",
            Self::AsusMuxDgpu => "AsusMuxDgpu",
            Self::Unknown => "",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum UserAction {
    Logout,
    Reboot,
    SwitchToIntegrated,
    DisableEgpu,
    None,
}

impl From<u32> for UserAction {
    fn from(a: u32) -> Self {
        match a {
            0 => Self::Logout,
            1 => Self::Reboot,
            2 => Self::SwitchToIntegrated,
            3 => Self::DisableEgpu,
            _ => Self::None,
        }
    }
}

impl UserAction {
    fn as_str(self) -> &'static str {
        match self {
            Self::Logout => "Log out to finish the switch",
            Self::Reboot => "Reboot to finish the switch",
            Self::SwitchToIntegrated => "Switch to Integrated first",
            Self::DisableEgpu => "Disable the eGPU first",
            Self::None => "",
        }
    }
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct GfxSnapshot {
    available: bool,
    vendor: String,
    mode: &'static str,
    pending_mode: &'static str,
    action: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    users: Option<Vec<String>>,
}

#[derive(Clone, Serialize)]
#[serde(untagged)]
enum GfxState {
    Missing { available: bool, missing: bool },
    Ready(GfxSnapshot),
}

#[derive(Clone)]
pub struct Handle {
    state: watch::Sender<Option<GfxState>>,
    topic: Topic,
}

pub fn spawn(topic: Topic) -> Handle {
    let (state, _rx) = watch::channel(None);
    let handle = Handle { state, topic: topic.clone() };
    let h = handle.clone();
    crate::proto::supervise("gfx", topic, move || run(h.clone()));
    handle
}

impl Handle {
    fn set_missing(&self) {
        let next = GfxState::Missing { available: false, missing: true };
        self.state.send_replace(Some(next.clone()));
        self.topic.set(next);
    }

    fn publish(&self, mut snap: GfxSnapshot) {
        self.state.send_modify(|cur| {
            if let Some(GfxState::Ready(prev)) = cur {
                snap.users = prev.users.clone();
            }
            let next = GfxState::Ready(snap);
            self.topic.set(&next);
            *cur = Some(next);
        });
    }

    pub async fn refresh(&self) -> Result<()> {
        let users = tokio::task::spawn_blocking(|| holders(Path::new("/proc"), &dgpu_nodes())).await?;
        self.state.send_modify(|cur| {
            if let Some(GfxState::Ready(snap)) = cur {
                snap.users = Some(users);
                self.topic.set(&*snap);
            }
        });
        Ok(())
    }
}

async fn run(handle: Handle) -> Result<()> {
    let conn = Connection::system().await.ctx("system bus")?;
    let dbus = zbus::fdo::DBusProxy::new(&conn).await?;

    if !dbus.name_has_owner(NAME.try_into()?).await? {
        handle.set_missing();
        let mut owners = dbus.receive_name_owner_changed_with_args(&[(0, NAME)]).await?;
        loop {
            let change = owners.next().await.ok_or(Error::StreamEnded("D-Bus"))?;
            if change.args()?.new_owner().is_some() {
                break;
            }
        }
    }

    let daemon = DaemonProxy::new(&conn).await?;
    let signals = |member: &'static str| -> Result<MatchRule<'static>> {
        Ok(MatchRule::builder()
            .msg_type(zbus::message::Type::Signal)
            .sender(NAME)
            .interface("org.supergfxctl.Daemon")
            .member(member)
            .build()?)
    };
    let mut events = stream::select_all([
        MessageStream::for_match_rule(signals("NotifyGfx")?, &conn, None).await?,
        MessageStream::for_match_rule(signals("NotifyGfxStatus")?, &conn, None).await?,
        MessageStream::for_match_rule(signals("NotifyAction")?, &conn, None).await?,
    ]);

    let mut owner = dbus.receive_name_owner_changed_with_args(&[(0, NAME)]).await?;

    loop {
        let mode = GfxMode::from(daemon.mode().await.ctx("supergfxd Mode")?);
        let pending = daemon.pending_mode().await.map(GfxMode::from).unwrap_or(GfxMode::Unknown);
        let action = daemon.pending_user_action().await.map(UserAction::from).unwrap_or(UserAction::None);
        handle.publish(GfxSnapshot {
            available: true,
            vendor: daemon.vendor().await.unwrap_or_default(),
            mode: mode.as_str(),

            pending_mode: if pending != mode { pending.as_str() } else { "" },
            action: action.as_str(),
            users: None,
        });

        tokio::select! {
            ev = events.next() => { ev.ok_or(Error::StreamEnded("D-Bus"))??; }
            _ = owner.next() => return Err(Error::Restarted("supergfxd")),
        }

        settle(&mut events, Duration::from_millis(200), "D-Bus").await?;
    }
}

fn dgpu_nodes() -> BTreeSet<PathBuf> {
    let mut nodes = BTreeSet::new();
    if let Ok(dev) = std::fs::read_dir("/dev") {
        for e in dev.flatten() {
            let name = e.file_name();
            let name = name.to_string_lossy();
            if name.strip_prefix("nvidia").is_some_and(|n| !n.is_empty() && n.chars().all(|c| c.is_ascii_digit())) {
                nodes.insert(e.path());
            }
        }
    }
    if let Ok(pci) = std::fs::read_dir("/sys/bus/pci/devices") {
        for d in pci.flatten().map(|e| e.path()) {
            let read = |f: &str| std::fs::read_to_string(d.join(f)).map(|s| s.trim().to_string()).unwrap_or_default();
            if !read("class").starts_with("0x03") || read("boot_vga") == "1" {
                continue;
            }
            if let Ok(drm) = std::fs::read_dir(d.join("drm")) {
                for n in drm.flatten() {
                    let n = n.file_name().to_string_lossy().to_string();
                    if n.starts_with("renderD") {
                        nodes.insert(PathBuf::from("/dev/dri").join(n));
                    }
                }
            }
        }
    }
    nodes
}

fn process_name(proc_dir: &Path) -> Option<String> {
    let cmdline = std::fs::read(proc_dir.join("cmdline")).ok()?;
    let argv0 = cmdline.split(|b| *b == 0).next().filter(|a| !a.is_empty()).map(|a| String::from_utf8_lossy(a).into_owned());
    let raw = match argv0 {

        Some(a) => a.rsplit('/').next().unwrap_or_default().split(':').next().unwrap_or_default().to_string(),
        None => std::fs::read_to_string(proc_dir.join("comm")).ok()?,
    };
    let name = raw.trim().trim_start_matches('.').trim_end_matches("-wrapped").to_string();
    (!name.is_empty()).then_some(name)
}

fn holders(proc_root: &Path, nodes: &BTreeSet<PathBuf>) -> Vec<String> {
    let Ok(entries) = std::fs::read_dir(proc_root) else { return Vec::new() };
    let me = std::process::id().to_string();
    let names: BTreeSet<String> = entries
        .flatten()
        .filter(|e| e.file_name().to_str().is_some_and(|n| n.chars().all(|c| c.is_ascii_digit()) && n != me))
        .filter(|e| {
            std::fs::read_dir(e.path().join("fd"))
                .map(|fds| fds.flatten().any(|fd| std::fs::read_link(fd.path()).is_ok_and(|t| nodes.contains(&t))))
                .unwrap_or(false)
        })
        .filter_map(|e| process_name(&e.path()))

        .filter(|n| n != "hypruiqt-helper")
        .collect();
    names.into_iter().collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;

    #[test]
    fn names() {
        assert_eq!(GfxMode::from(0).as_str(), "Hybrid");
        assert_eq!(GfxMode::from(1).as_str(), "Integrated");
        assert_eq!(GfxMode::from(6).as_str(), "");
        assert_eq!(UserAction::from(1).as_str(), "Reboot to finish the switch");
        assert_eq!(UserAction::from(4).as_str(), "");
    }

    #[test]
    fn finds_holders() {
        let root = tempfile::tempdir().unwrap();
        let proc = |pid: &str, argv0: &str, fds: &[&str]| {
            let dir = root.path().join(pid);
            std::fs::create_dir_all(dir.join("fd")).unwrap();
            std::fs::write(dir.join("comm"), "cut-at-15-bytes\n").unwrap();
            std::fs::write(dir.join("cmdline"), format!("{argv0}\0--flag\0")).unwrap();
            for (i, t) in fds.iter().enumerate() {
                symlink(t, dir.join("fd").join(i.to_string())).unwrap();
            }
        };
        proc("10", "/nix/store/x-telegram/bin/.Telegram-wrapped", &["/dev/dri/renderD129"]);
        proc("11", "steam", &["/dev/nvidia0", "/dev/null"]);
        proc("12", "steam", &["/dev/nvidia0"]);
        proc("13", "tmux: server", &["/dev/nvidia0"]);
        proc("14", "foot", &["/dev/dri/renderD128"]);
        proc("self", "x", &["/dev/nvidia0"]);
        let nodes: BTreeSet<PathBuf> = ["/dev/nvidia0", "/dev/dri/renderD129"].into_iter().map(PathBuf::from).collect();
        assert_eq!(holders(root.path(), &nodes), ["Telegram", "steam", "tmux"]);
    }
}
