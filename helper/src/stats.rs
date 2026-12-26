use std::borrow::Cow;
use std::collections::{HashSet, VecDeque};
use std::ffi::OsString;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

use nvml_wrapper::Nvml;
use nvml_wrapper::enum_wrappers::device::TemperatureSensor;
use serde::{Deserialize, Serialize};
use serde_json::json;
use sysinfo::{CpuRefreshKind, Disks, MemoryRefreshKind, Networks, RefreshKind, System};

use crate::error::Result;
use crate::proto::Topic;

const HISTORY: usize = 600;
const CHART: usize = 60;
const REAL_FS: &[&str] = &["ext4", "ext3", "btrfs", "xfs", "f2fs", "vfat", "exfat", "ntfs", "ntfs3", "zfs", "bcachefs"];

pub fn spawn(sys: Topic, net: Topic) {
    std::thread::Builder::new()
        .name("stats".into())
        .spawn(move || run(sys, net))
        .expect("spawn stats thread");
}

fn read(path: impl AsRef<Path>) -> Option<String> {
    fs::read_to_string(path).ok().map(|s| s.trim().to_string())
}

fn read_u64(path: impl AsRef<Path>) -> Option<u64> {
    read(path)?.parse().ok()
}

fn hwmon_in(dir: &Path) -> Option<PathBuf> {
    let first_hwmon = |d: PathBuf| -> Option<PathBuf> {
        fs::read_dir(d)
            .ok()?
            .flatten()
            .find(|e| e.file_name().to_str().is_some_and(|n| n.starts_with("hwmon") && n != "hwmon"))
            .map(|e| e.path())
    };
    first_hwmon(dir.join("hwmon")).or_else(|| first_hwmon(dir.to_path_buf()))
}

fn temp_c(path: impl AsRef<Path>) -> Option<f64> {
    read_u64(path).map(|m| m as f64 / 1000.0)
}

fn cpu_temp() -> Option<f64> {
    let mut best = None;
    for entry in fs::read_dir("/sys/class/hwmon").ok()?.flatten() {
        let dir = entry.path();
        let name = read(dir.join("name")).unwrap_or_default();
        if !matches!(name.as_str(), "k10temp" | "zenpower" | "coretemp" | "cpu_thermal") {
            continue;
        }
        for i in 1..=16 {
            let label = read(dir.join(format!("temp{i}_label"))).unwrap_or_default();
            let wanted = matches!(label.as_str(), "Tctl" | "Tdie" | "Package id 0") || (label.is_empty() && i == 1);
            if wanted && let Some(t) = temp_c(dir.join(format!("temp{i}_input"))) {

                if label == "Tdie" {
                    return Some(t);
                }
                best = best.or(Some(t));
            }
        }
    }
    best
}

fn disk_temp(source: &str) -> Option<f64> {
    let part = source.strip_prefix("/dev/")?;
    let real = fs::canonicalize(format!("/sys/class/block/{part}")).ok()?;

    let disk = if real.join("partition").exists() { real.parent()?.to_path_buf() } else { real };
    temp_c(hwmon_in(&disk.join("device"))?.join("temp1_input"))
}

fn physical_interfaces() -> HashSet<OsString> {
    fs::read_dir("/sys/class/net")
        .map(|d| {
            d.flatten()
                .filter(|e| e.path().join("device").exists())
                .map(|e| e.file_name())
                .collect()
        })
        .unwrap_or_default()
}

#[derive(Debug, Serialize, Deserialize, PartialEq)]
struct Gpu {
    name: String,
    vendor: Cow<'static, str>,
    usage: Option<u32>,
    temp: Option<f64>,
    #[serde(rename = "vramUsed")]
    vram_used: Option<u64>,
    #[serde(rename = "vramTotal")]
    vram_total: Option<u64>,
    #[serde(rename = "powerW")]
    power_w: Option<f64>,

    #[serde(skip_serializing_if = "Option::is_none")]
    power: Option<String>,
}

fn runtime_pm_gpus() -> Vec<(PathBuf, &'static str)> {
    let Ok(devices) = fs::read_dir("/sys/bus/pci/devices") else { return Vec::new() };
    devices
        .flatten()
        .map(|e| e.path())
        .filter(|d| read(d.join("class")).is_some_and(|c| c.starts_with("0x03")))
        .filter(|d| read(d.join("power/control")).as_deref() == Some("auto"))
        .filter(|d| read(d.join("boot_vga")).as_deref() != Some("1"))
        .map(|d| {
            let vendor = match read(d.join("vendor")).as_deref() {
                Some("0x10de") => "nvidia",
                Some("0x1002") => "amd",
                Some("0x8086") => "intel",
                _ => "gpu",
            };
            (d, vendor)
        })
        .collect()
}

fn sleeping_gpus(devices: &[(PathBuf, &'static str)]) -> Vec<(PathBuf, Gpu)> {
    devices
        .iter()
        .map(|(dev, vendor)| (dev.clone(), Gpu {
            name: match *vendor {
                "nvidia" => "NVIDIA dGPU".into(),
                "amd" => "Radeon dGPU".into(),
                other => format!("{other} dGPU"),
            },
            vendor: Cow::Borrowed(*vendor),
            usage: None,
            temp: None,
            vram_used: None,
            vram_total: None,
            power_w: None,
            power: Some(read(dev.join("power/runtime_status")).unwrap_or_default()),
        }))
        .collect()
}

#[derive(Serialize)]
struct Disk {
    mount: String,
    fs: String,
    used: u64,
    total: u64,
    temp: Option<f64>,
}

fn nvml() -> Option<Nvml> {

    Nvml::init()
        .or_else(|_| Nvml::builder().lib_path("/run/opengl-driver/lib/libnvidia-ml.so.1".as_ref()).init())
        .ok()
}

fn nvidia_gpus(nvml: &Nvml) -> Vec<(String, Gpu)> {
    let count = nvml.device_count().unwrap_or(0);
    (0..count)
        .filter_map(|i| nvml.device_by_index(i).ok())
        .map(|d| {
            let mem = d.memory_info().ok();
            let bus = d.pci_info().map(|p| p.bus_id.to_lowercase()).unwrap_or_default();
            (bus, Gpu {
                name: d.name().unwrap_or_else(|_| "NVIDIA GPU".into()).replace("NVIDIA GeForce ", ""),
                vendor: Cow::Borrowed("nvidia"),
                usage: d.utilization_rates().ok().map(|u| u.gpu),
                temp: d.temperature(TemperatureSensor::Gpu).ok().map(f64::from),
                vram_used: mem.as_ref().map(|m| m.used),
                vram_total: mem.as_ref().map(|m| m.total),
                power_w: d.power_usage().ok().map(|mw| mw as f64 / 1000.0),
                power: None,
            })
        })
        .collect()
}

const DGPU_SAMPLE_EVERY: Duration = Duration::from_secs(15);
const PROBE_TIMEOUT: Duration = Duration::from_secs(5);

pub fn run_gpu_probe() -> Result<()> {
    let samples = nvml().map(|n| nvidia_gpus(&n)).unwrap_or_default();
    serde_json::to_writer(std::io::stdout(), &samples)?;
    Ok(())
}

fn probe_nvidia_subprocess() -> Vec<(String, Gpu)> {
    let Ok(exe) = std::env::current_exe() else { return Vec::new() };
    let Ok(mut child) = Command::new(exe)
        .arg("gpu-probe")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
    else {
        return Vec::new();
    };

    let deadline = Instant::now() + PROBE_TIMEOUT;
    let status = loop {
        match child.try_wait() {
            Ok(Some(status)) => break Some(status),
            Ok(None) => {
                if Instant::now() >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    break None;
                }
                std::thread::sleep(Duration::from_millis(20));
            }
            Err(_) => break None,
        }
    };
    if !status.is_some_and(|s| s.success()) {
        return Vec::new();
    }
    let Some(mut stdout) = child.stdout.take() else { return Vec::new() };
    let mut buf = Vec::new();
    if stdout.read_to_end(&mut buf).is_err() {
        return Vec::new();
    }
    serde_json::from_slice(&buf).unwrap_or_default()
}

fn fill_awake_dgpus(gpus: &mut [(PathBuf, Gpu)], cache: &mut Option<(Instant, Vec<(String, Gpu)>)>) {
    let awake = |g: &Gpu| g.vendor == "nvidia" && g.power.as_deref() == Some("active");
    if !gpus.iter().any(|(_, g)| awake(g)) {
        return;
    }
    if cache.as_ref().is_none_or(|(at, _)| at.elapsed() >= DGPU_SAMPLE_EVERY) {
        *cache = Some((Instant::now(), probe_nvidia_subprocess()));
    }
    let Some((_, samples)) = cache else { return };
    for (dev, gpu) in gpus.iter_mut().filter(|(_, g)| awake(g)) {

        let addr = dev.file_name().and_then(|n| n.to_str()).unwrap_or_default().to_lowercase();
        if let Some((_, s)) = samples.iter().find(|(bus, _)| !addr.is_empty() && bus.ends_with(&addr)) {
            gpu.name.clone_from(&s.name);
            gpu.usage = s.usage;
            gpu.temp = s.temp;
            gpu.vram_used = s.vram_used;
            gpu.vram_total = s.vram_total;
            gpu.power_w = s.power_w;
        }
    }
}

fn amd_gpus() -> Vec<Gpu> {
    let Ok(cards) = fs::read_dir("/sys/class/drm") else { return Vec::new() };
    cards
        .flatten()
        .filter(|e| e.file_name().to_str().is_some_and(|n| n.starts_with("card") && !n.contains('-')))
        .map(|e| e.path().join("device"))
        .filter(|dev| read(dev.join("vendor")).as_deref() == Some("0x1002") && dev.join("gpu_busy_percent").exists())

        .filter(|dev| read(dev.join("power/control")).as_deref() != Some("auto") || read(dev.join("boot_vga")).as_deref() == Some("1"))
        .map(|dev| {
            let hwmon = hwmon_in(&dev);
            Gpu {
                name: read(dev.join("product_name")).filter(|n| !n.is_empty()).unwrap_or_else(|| "Radeon".into()),
                vendor: Cow::Borrowed("amd"),
                usage: read_u64(dev.join("gpu_busy_percent")).map(|v| v as u32),
                temp: hwmon.as_ref().and_then(|h| temp_c(h.join("temp1_input"))),
                vram_used: read_u64(dev.join("mem_info_vram_used")),
                vram_total: read_u64(dev.join("mem_info_vram_total")),
                power_w: hwmon.as_ref().and_then(|h| read_u64(h.join("power1_average")).or_else(|| read_u64(h.join("power1_input")))).map(|uw| uw as f64 / 1e6),
                power: None,
            }
        })
        .collect()
}

fn read_disks(disks: &mut Disks) -> Vec<Disk> {
    disks.refresh(true);

    let mut entries: Vec<_> = disks.iter().collect();
    entries.sort_by_key(|d| (d.mount_point().as_os_str().len(), d.mount_point().as_os_str()));

    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for d in entries {
        let fs = d.file_system().to_string_lossy().into_owned();
        if !REAL_FS.contains(&fs.as_str()) {
            continue;
        }
        let source = d.name().to_string_lossy().into_owned();
        if !seen.insert(source.clone()) {
            continue;
        }
        let total = d.total_space();
        if total == 0 {
            continue;
        }
        let used = total.saturating_sub(d.available_space());
        let mount = d.mount_point().to_string_lossy().into_owned();
        out.push(Disk { temp: disk_temp(&source), mount, fs, used, total });
    }
    out
}

#[derive(Default, Clone, Copy, Serialize)]
struct Rate {
    rx: u64,
    tx: u64,
}

fn sum<'a>(samples: impl Iterator<Item = &'a Rate>) -> Rate {
    samples.fold(Rate::default(), |a, s| Rate { rx: a.rx + s.rx, tx: a.tx + s.tx })
}

fn run(sys_topic: Topic, net_topic: Topic) {
    let pm_gpus = runtime_pm_gpus();

    let nvml = if pm_gpus.iter().any(|(_, v)| *v == "nvidia") { None } else { nvml() };

    let mut system = System::new_with_specifics(
        RefreshKind::nothing()
            .with_cpu(CpuRefreshKind::nothing())
            .with_memory(MemoryRefreshKind::nothing().with_ram().with_swap()),
    )
    .expect("read system stats");
    let mut networks = Networks::new_with_refreshed_list().expect("read network stats");
    let mut disks = Disks::new_with_refreshed_list().expect("read disk stats");

    let mut prev_net = Instant::now();
    let mut history: VecDeque<Rate> = VecDeque::with_capacity(HISTORY);
    let mut interfaces = physical_interfaces();
    let mut disk_cache: Vec<Disk> = Vec::new();
    let mut dgpu_cache: Option<(Instant, Vec<(String, Gpu)>)> = None;
    let mut tick: u64 = 0;

    loop {
        let started = Instant::now();

        if tick.is_multiple_of(30) {
            interfaces = physical_interfaces();
        }
        if tick > 0 {
            networks.refresh(true);
            let now = Instant::now();
            let secs = now.duration_since(prev_net).as_secs_f64().max(0.001);
            prev_net = now;
            let (mut rx, mut tx) = (0u64, 0u64);
            for (name, data) in &networks {
                if interfaces.contains(name) {
                    rx += data.received();
                    tx += data.transmitted();
                }
            }
            if history.len() == HISTORY {
                history.pop_front();
            }
            history.push_back(Rate { rx: (rx as f64 / secs) as u64, tx: (tx as f64 / secs) as u64 });
        }
        let last1m = sum(history.iter().rev().take(60));
        let n1m = history.len().clamp(1, 60) as u64;
        let chart: Vec<[u64; 2]> = history.iter().rev().take(CHART).rev().map(|r| [r.rx, r.tx]).collect();
        net_topic.set(json!({
            "current": history.back().copied().unwrap_or_default(),
            "last1m": last1m,
            "last10m": sum(history.iter()),
            "avg1m": Rate { rx: last1m.rx / n1m, tx: last1m.tx / n1m },
            "history": chart,
        }));

        if tick.is_multiple_of(2) {
            system.refresh_cpu_usage();
            system.refresh_memory_specifics(MemoryRefreshKind::nothing().with_ram().with_swap());
            let usage = (tick > 0).then(|| system.global_cpu_usage().round() as u32);

            let total_kib = system.total_memory() / 1024;
            let avail_kib = system.available_memory() / 1024;
            let ram_used = total_kib.saturating_sub(avail_kib);
            let swap_total = system.total_swap() / 1024;
            let swap_used = system.used_swap() / 1024;

            if tick.is_multiple_of(30) {
                disk_cache = read_disks(&mut disks);
            }
            let mut gpus: Vec<Gpu> = nvml.as_ref().map(nvidia_gpus).unwrap_or_default().into_iter().map(|(_, g)| g).collect();
            gpus.extend(amd_gpus());
            let mut dgpus = sleeping_gpus(&pm_gpus);
            fill_awake_dgpus(&mut dgpus, &mut dgpu_cache);
            gpus.extend(dgpus.into_iter().map(|(_, g)| g));

            sys_topic.set(json!({
                "cpu": { "usage": usage, "temp": cpu_temp() },
                "ram": {
                    "usage": (100 * ram_used).checked_div(total_kib).unwrap_or(0),
                    "usedKiB": ram_used,
                    "totalKiB": total_kib,
                    "swapUsedKiB": swap_used,
                    "swapTotalKiB": swap_total,
                },
                "gpus": gpus,
                "disks": &disk_cache,
            }));
        }

        tick += 1;
        std::thread::sleep(Duration::from_secs(1).saturating_sub(started.elapsed()));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gpu_probe_json_roundtrip() {
        let samples = vec![(
            "00000000:01:00.0".to_string(),
            Gpu {
                name: "RTX 4060 Laptop GPU".into(),
                vendor: Cow::Borrowed("nvidia"),
                usage: Some(42),
                temp: Some(61.0),
                vram_used: Some(1024),
                vram_total: Some(8192),
                power_w: Some(25.5),
                power: None,
            },
        )];
        let json = serde_json::to_vec(&samples).unwrap();
        let decoded: Vec<(String, Gpu)> = serde_json::from_slice(&json).unwrap();
        assert_eq!(decoded, samples);
    }
}
