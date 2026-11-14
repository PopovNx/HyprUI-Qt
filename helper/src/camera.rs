use std::collections::HashMap;
use std::path::Path;
use std::time::Duration;

use futures_util::StreamExt;
use inotify::{EventMask, Inotify, WatchDescriptor, WatchMask, Watches};
use serde::Serialize;

use crate::error::{Error, Result, ResultExt};
use crate::proto::Topic;

const DEV: &str = "/dev";
const PROC: &str = "/proc";

#[derive(Debug, Serialize, PartialEq, Eq, PartialOrd, Ord)]
pub struct Holder {
    pub pid: u32,
    pub comm: String,
}

#[derive(Serialize)]
struct Snapshot {
    available: bool,
    devices: Vec<String>,
    holders: Vec<Holder>,
}

pub fn spawn(topic: Topic) {
    crate::proto::supervise("camera", topic.clone(), move || run(topic.clone()));
}

async fn run(topic: Topic) -> Result<()> {
    let inotify = Inotify::init().ctx("inotify init")?;
    let dev_wd = inotify
        .watches()
        .add(DEV, WatchMask::CREATE | WatchMask::DELETE)
        .ctx("watch /dev")?;
    let mut events = inotify.into_event_stream([0u8; 4096])?;
    let mut watched: HashMap<WatchDescriptor, String> = HashMap::new();
    let mut relist = true;

    loop {
        if relist {
            rewatch(&mut events.watches(), &mut watched)?;
        }
        let devices = {
            let mut d: Vec<String> = watched.values().cloned().collect();
            d.sort();
            d
        };
        let holders = if devices.is_empty() {
            Vec::new()
        } else {
            tokio::task::spawn_blocking(|| scan(Path::new(PROC))).await?
        };
        topic.set(Snapshot { available: true, devices, holders });

        relist = false;
        let mut first = true;
        loop {
            let next = if first {
                events.next().await
            } else {
                match tokio::time::timeout(Duration::from_millis(200), events.next()).await {
                    Ok(ev) => ev,
                    Err(_) => break,
                }
            };
            first = false;
            let ev = next.ok_or(Error::StreamEnded("inotify"))??;
            if ev.wd == dev_wd {
                let is_video = ev.name.as_ref().and_then(|n| n.to_str()).is_some_and(|n| n.starts_with("video"));
                relist |= is_video;
            }
            if ev.mask.contains(EventMask::IGNORED) {
                watched.remove(&ev.wd);
            }
        }
    }
}

fn rewatch(watches: &mut Watches, watched: &mut HashMap<WatchDescriptor, String>) -> Result<()> {
    for (wd, _) in watched.drain() {
        let _ = watches.remove(wd);
    }
    for name in video_devices(Path::new(DEV))? {
        let path = format!("{DEV}/{name}");
        match watches.add(&path, WatchMask::OPEN | WatchMask::CLOSE) {
            Ok(wd) => {
                watched.insert(wd, path);
            }

            Err(e) => eprintln!("[camera] watch {path}: {e}"),
        }
    }
    Ok(())
}

fn video_devices(dev: &Path) -> Result<Vec<String>> {
    Ok(std::fs::read_dir(dev)?
        .filter_map(|e| e.ok()?.file_name().into_string().ok())
        .filter(|n| n.starts_with("video"))
        .collect())
}

pub fn scan(proc_root: &Path) -> Vec<Holder> {
    let Ok(entries) = std::fs::read_dir(proc_root) else {
        return Vec::new();
    };
    let mut holders: Vec<Holder> = entries
        .filter_map(|entry| {
            let entry = entry.ok()?;
            let pid: u32 = entry.file_name().to_str()?.parse().ok()?;
            let holds = std::fs::read_dir(entry.path().join("fd")).ok()?.any(|fd| {
                fd.ok()
                    .and_then(|fd| std::fs::read_link(fd.path()).ok())
                    .is_some_and(|target| target.to_string_lossy().starts_with("/dev/video"))
            });
            if !holds {
                return None;
            }
            let comm = std::fs::read_to_string(entry.path().join("comm")).ok()?.trim_end().to_string();
            let internal = comm.starts_with("pipewire") || comm.starts_with("wireplumber");
            (!internal).then_some(Holder { pid, comm })
        })
        .collect();
    holders.sort();
    holders
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;

    fn process(root: &Path, pid: &str, comm: &str, fds: &[&str]) {
        let dir = root.join(pid);
        std::fs::create_dir_all(dir.join("fd")).unwrap();
        std::fs::write(dir.join("comm"), format!("{comm}\n")).unwrap();
        for (i, target) in fds.iter().enumerate() {
            symlink(target, dir.join("fd").join(i.to_string())).unwrap();
        }
    }

    #[test]
    fn finds_camera_holders() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        process(root, "300", "firefox", &["/dev/null", "/dev/video0"]);
        process(root, "120", "obs", &["/dev/video2"]);
        process(root, "200", "pipewire", &["/dev/video0"]);
        process(root, "201", "wireplumber", &["/dev/video0"]);
        process(root, "400", "bash", &["/dev/pts/1"]);
        process(root, "500", "vim", &["/home/user/video0"]);
        std::fs::create_dir_all(root.join("self/fd")).unwrap();
        std::fs::create_dir_all(root.join("600")).unwrap();

        assert_eq!(
            scan(root),
            vec![
                Holder { pid: 120, comm: "obs".into() },
                Holder { pid: 300, comm: "firefox".into() },
            ]
        );
    }

    #[test]
    fn missing_proc_is_empty() {
        assert!(scan(Path::new("/nonexistent")).is_empty());
    }
}
