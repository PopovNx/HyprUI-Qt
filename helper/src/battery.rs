use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

use serde::Serialize;
use tokio::process::Command;
use tokio::sync::Notify;

use crate::error::{Error, Result, ResultExt};
use crate::proto::Topic;

const POWER_SUPPLY: &str = "/sys/class/power_supply";
const POLL_EVERY: Duration = Duration::from_secs(5);
const CMD_TIMEOUT: Duration = Duration::from_secs(10);

#[derive(Debug, Default, Clone, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot {
    pub present: bool,
    pub on_ac: Option<bool>,
    pub charge_limit: u32,
    pub cycles: u32,
    pub health: u32,
}

#[derive(Clone)]
pub struct Handle(Arc<Notify>);

pub fn spawn(topic: Topic) -> Handle {
    let wake = Arc::new(Notify::new());
    let w = wake.clone();
    tokio::spawn(async move { run(topic, w).await });
    Handle(wake)
}

impl Handle {
    pub fn refresh(&self) {
        self.0.notify_one();
    }

    pub async fn set_limit(&self, command: &[String], value: u8) -> Result<()> {
        let (program, args) = command.split_first().ok_or(Error::InvalidInput("limitCommand"))?;
        let out = tokio::time::timeout(
            CMD_TIMEOUT,
            Command::new(program).args(args).arg(value.to_string()).kill_on_drop(true).output(),
        )
        .await
        .map_err(|_| Error::Timeout)?
        .with_ctx(|| format!("run {program}"))?;

        if !out.status.success() {
            let err = String::from_utf8_lossy(&out.stderr);
            let stdout = String::from_utf8_lossy(&out.stdout);
            let msg = format!("{} {}", stdout.trim(), err.trim());
            return Err(Error::Message(if msg.trim().is_empty() {
                format!("{program} exited with {}", out.status)
            } else {
                msg.trim().to_string()
            }));
        }

        self.0.notify_one();
        Ok(())
    }
}

fn read_str(path: &Path) -> Option<String> {
    fs::read_to_string(path).ok().map(|s| s.trim().to_string())
}

fn read_u64(path: &Path) -> Option<u64> {
    read_str(path)?.parse().ok()
}

fn find_devices(root: &Path) -> (Option<PathBuf>, Option<PathBuf>) {
    let Ok(entries) = fs::read_dir(root) else {
        return (None, None);
    };
    let mut battery = None;
    let mut adapter = None;
    for entry in entries.flatten() {
        let path = entry.path();
        let name = entry.file_name().to_string_lossy().into_owned();
        match read_str(&path.join("type")).as_deref() {
            Some("Battery") if read_str(&path.join("scope")).as_deref() != Some("Device") && battery.is_none() => {
                battery = Some(path);
            }
            Some("Mains") if !name.starts_with("ucsi") && adapter.is_none() => {
                adapter = Some(path);
            }
            _ => {}
        }
    }
    (battery, adapter)
}

pub fn read_snapshot(root: &Path) -> Snapshot {
    let (Some(bat), adapter) = find_devices(root) else {
        return Snapshot::default();
    };
    let on_ac = adapter.and_then(|a| read_str(&a.join("online"))).map(|v| v == "1");
    let charge_limit = read_u64(&bat.join("charge_control_end_threshold")).unwrap_or(0) as u32;
    let cycles = read_u64(&bat.join("cycle_count")).unwrap_or(0) as u32;

    let health_pair = |full: &str, design: &str| -> Option<u32> {
        let f = read_u64(&bat.join(full))?;
        let d = read_u64(&bat.join(design))?;
        (f > 0 && d > 0).then(|| ((f as f64 / d as f64) * 100.0).round() as u32)
    };
    let health = health_pair("charge_full", "charge_full_design")
        .or_else(|| health_pair("energy_full", "energy_full_design"))
        .unwrap_or(0);

    Snapshot { present: true, on_ac, charge_limit, cycles, health }
}

async fn run(topic: Topic, wake: Arc<Notify>) {
    loop {
        let snap = tokio::task::spawn_blocking(|| read_snapshot(Path::new(POWER_SUPPLY)))
            .await
            .unwrap_or_default();
        let present = snap.present;
        topic.set(snap);

        if present {
            tokio::select! {
                _ = tokio::time::sleep(POLL_EVERY) => {}
                _ = wake.notified() => {}
            }
        } else {

            wake.notified().await;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_laptop_sysfs() {
        let tmp = tempfile::tempdir().unwrap();
        let bat = tmp.path().join("BAT0");
        fs::create_dir_all(&bat).unwrap();
        fs::write(bat.join("type"), "Battery\n").unwrap();
        fs::write(bat.join("charge_control_end_threshold"), "80\n").unwrap();
        fs::write(bat.join("cycle_count"), "42\n").unwrap();
        fs::write(bat.join("charge_full"), "4500000\n").unwrap();
        fs::write(bat.join("charge_full_design"), "5000000\n").unwrap();

        let ac = tmp.path().join("ACAD");
        fs::create_dir_all(&ac).unwrap();
        fs::write(ac.join("type"), "Mains\n").unwrap();
        fs::write(ac.join("online"), "1\n").unwrap();

        let mouse = tmp.path().join("hidpp_battery_0");
        fs::create_dir_all(&mouse).unwrap();
        fs::write(mouse.join("type"), "Battery\n").unwrap();
        fs::write(mouse.join("scope"), "Device\n").unwrap();

        assert_eq!(
            read_snapshot(tmp.path()),
            Snapshot { present: true, on_ac: Some(true), charge_limit: 80, cycles: 42, health: 90 }
        );
    }

    #[test]
    fn desktop_has_no_battery() {
        let tmp = tempfile::tempdir().unwrap();
        assert_eq!(read_snapshot(tmp.path()), Snapshot::default());
    }
}
