use std::collections::HashMap;
use std::ffi::c_void;
use std::os::raw::c_int;
use std::sync::mpsc::{self, RecvTimeoutError};
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};
use serde_json::json;
use tokio::sync::oneshot;
use virt::connect::Connect;
use virt::domain::DomainState;
use virt::enumutil::Enum;
use virt::sys;

use crate::error::{Error, Result, ResultExt};
use crate::proto::Topic;

const URI: &str = "qemu:///system";

#[derive(Debug, Clone, Copy, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Action {
    Start,
    Shutdown,
    Reboot,
    Destroy,
    Suspend,
    Resume,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Vm {
    pub name: String,
    pub state: &'static str,
    pub running: bool,
    pub vcpus: u32,
    #[serde(rename = "memKiB")]
    pub mem_kib: u64,
    #[serde(rename = "rssKiB")]
    pub rss_kib: u64,

    pub cpu: f64,
}

enum Req {
    Refresh,
    Live(bool),
    Act { name: String, verb: Action, reply: oneshot::Sender<Result<()>> },
}

#[derive(Clone)]
pub struct Handle(mpsc::Sender<Req>);

pub fn spawn(topic: Topic) -> Handle {
    let (tx, rx) = mpsc::channel();
    let events = tx.clone();
    std::thread::Builder::new()
        .name("libvirt".into())
        .spawn(move || worker(topic, rx, events))
        .expect("spawn libvirt thread");
    Handle(tx)
}

impl Handle {
    pub async fn act(&self, name: String, verb: Action) -> Result<()> {
        let (reply, rx) = oneshot::channel();
        self.0.send(Req::Act { name, verb, reply }).map_err(|_| Error::Unavailable("libvirt thread"))?;
        rx.await.map_err(|_| Error::Unavailable("libvirt thread"))?
    }

    pub fn set_live(&self, on: bool) {
        let _ = self.0.send(Req::Live(on));
    }
}

fn state_name(state: &virt::domain::DomainStateEnum) -> &'static str {
    match state {
        Enum::Known(DomainState::NoState) => "no state",
        Enum::Known(DomainState::Running) => "running",
        Enum::Known(DomainState::Blocked) => "blocked",
        Enum::Known(DomainState::Paused) => "paused",
        Enum::Known(DomainState::Shutdown) => "shutting down",
        Enum::Known(DomainState::Shutoff) => "shut off",
        Enum::Known(DomainState::Crashed) => "crashed",
        Enum::Known(DomainState::PMSuspended) => "suspended",
        _ => "unknown",
    }
}

pub fn cpu_percent(prev: (u64, Instant), now: (u64, Instant), vcpus: u32) -> f64 {
    let wall = now.1.saturating_duration_since(prev.1).as_nanos() as f64;
    if wall <= 0.0 || vcpus == 0 || now.0 < prev.0 {
        return -1.0;
    }
    ((now.0 - prev.0) as f64 / (wall * vcpus as f64) * 100.0).min(100.0)
}

fn act(conn: &Connect, name: &str, verb: Action) -> Result<()> {
    let dom = conn.lookup_domain_by_name(name)?;
    match verb {
        Action::Start => dom.create().map(|_| ())?,
        Action::Shutdown => dom.shutdown()?,
        Action::Reboot => dom.reboot(0)?,
        Action::Destroy => dom.destroy()?,
        Action::Suspend => dom.suspend()?,
        Action::Resume => dom.resume()?,
    }
    Ok(())
}

#[derive(Default)]
struct Sampler {

    last: HashMap<String, (u64, Instant, f64)>,
}

impl Sampler {
    fn snapshot(&mut self, conn: &Connect) -> Result<Vec<Vm>> {
        let now = Instant::now();
        let mut last = HashMap::new();
        let mut vms = Vec::new();
        for dom in conn.list_all_domains(0)? {
            let (Ok(name), Ok(info)) = (dom.name(), dom.info()) else { continue };
            let running = matches!(info.state, Enum::Known(DomainState::Running));
            let mut cpu = -1.0;
            let mut rss_kib = 0;
            if running {
                let sample = match self.last.get(&name) {
                    Some(&(time, at, pct)) if now.duration_since(at) < Duration::from_secs(1) => (time, at, pct),
                    Some(&(time, at, _)) => (info.cpu_time, now, cpu_percent((time, at), (info.cpu_time, now), info.nr_virt_cpu)),
                    None => (info.cpu_time, now, -1.0),
                };
                cpu = sample.2;
                last.insert(name.clone(), sample);
                rss_kib = dom
                    .memory_stats(0)
                    .ok()
                    .and_then(|stats| stats.into_iter().find(|s| s.tag == sys::VIR_DOMAIN_MEMORY_STAT_RSS))
                    .map(|s| s.val)
                    .unwrap_or(0);
            }
            vms.push(Vm {
                state: state_name(&info.state),
                running,
                vcpus: info.nr_virt_cpu,
                mem_kib: info.max_mem,
                rss_kib,
                cpu,
                name,
            });
        }
        self.last = last;
        vms.sort_by(|a, b| b.running.cmp(&a.running).then_with(|| a.name.cmp(&b.name)));
        Ok(vms)
    }
}

unsafe extern "C" fn on_lifecycle(_: sys::virConnectPtr, _: sys::virDomainPtr, _: c_int, _: c_int, opaque: *mut c_void) -> c_int {

    let tx = unsafe { &*(opaque as *const mpsc::Sender<Req>) };
    let _ = tx.send(Req::Refresh);
    0
}

unsafe extern "C" fn free_sender(opaque: *mut c_void) {

    drop(unsafe { Box::from_raw(opaque as *mut mpsc::Sender<Req>) });
}

fn register_events(conn: &Connect, tx: mpsc::Sender<Req>) -> Result<c_int> {
    let opaque = Box::into_raw(Box::new(tx)) as *mut c_void;
    type Lifecycle = unsafe extern "C" fn(sys::virConnectPtr, sys::virDomainPtr, c_int, c_int, *mut c_void) -> c_int;
    type Generic = unsafe extern "C" fn(sys::virConnectPtr, sys::virDomainPtr, *mut c_void);

    let id = unsafe {
        let cb = std::mem::transmute::<Lifecycle, Generic>(on_lifecycle);
        sys::virConnectDomainEventRegisterAny(
            conn.as_ptr(),
            std::ptr::null_mut(),
            sys::VIR_DOMAIN_EVENT_ID_LIFECYCLE as c_int,
            Some(cb),
            opaque,
            Some(free_sender),
        )
    };
    if id < 0 {

        unsafe { free_sender(opaque) };
        return Err(Error::Message("cannot subscribe to libvirt events".into()));
    }
    Ok(id)
}

fn worker(topic: Topic, rx: mpsc::Receiver<Req>, events: mpsc::Sender<Req>) {

    virt::error::clear_error_callback();

    if let Err(e) = virt::event::event_register_default_impl().ctx("libvirt event loop") {
        topic.unavailable(&e);
        return;
    }
    std::thread::Builder::new()
        .name("libvirt-events".into())
        .spawn(|| {
            loop {
                if virt::event::event_run_default_impl().is_err() {
                    std::thread::sleep(Duration::from_secs(1));
                }
            }
        })
        .expect("spawn libvirt event thread");

    let mut delay = Duration::from_secs(1);
    loop {
        let started = Instant::now();
        let err = session(&topic, &rx, &events).unwrap_err();
        let missing = matches!(err, Error::Missing);
        if !missing {
            eprintln!("[libvirt] {err}; retrying in {}s", delay.as_secs());
        }
        topic.unavailable(&err);
        if started.elapsed() > Duration::from_secs(60) {
            delay = Duration::from_secs(1);
        }

        let wait = if missing { Duration::from_secs(30) } else { delay };
        let deadline = Instant::now() + wait;
        while let Some(left) = deadline.checked_duration_since(Instant::now()) {
            match rx.recv_timeout(left) {
                Ok(Req::Act { reply, .. }) => {
                    let _ = reply.send(Err(Error::Unavailable("libvirt")));
                }
                Ok(_) | Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => return,
            }
        }
        if !missing {
            delay = (delay * 2).min(Duration::from_secs(30));
        }
    }
}

fn session(topic: &Topic, rx: &mpsc::Receiver<Req>, events: &mpsc::Sender<Req>) -> Result<()> {
    if !std::path::Path::new("/run/libvirt/libvirt-sock").exists() {
        return Err(Error::Missing);
    }
    let conn = Connect::open(Some(URI))?;
    let callback = register_events(&conn, events.clone())?;
    let mut sampler = Sampler::default();
    let mut live = false;

    let result = (|| -> Result<()> {
        let publish = |sampler: &mut Sampler| -> Result<bool> {
            let vms = sampler.snapshot(&conn)?;
            let any_running = vms.iter().any(|v| v.running);
            topic.set(json!({ "available": true, "domains": vms }));
            Ok(any_running)
        };
        let mut any_running = publish(&mut sampler)?;
        loop {

            let tick = if live && any_running { Duration::from_secs(2) } else { Duration::from_secs(10) };
            match rx.recv_timeout(tick) {
                Ok(Req::Refresh) => any_running = publish(&mut sampler)?,
                Ok(Req::Live(on)) => {
                    live = on;
                    if on {
                        any_running = publish(&mut sampler)?;
                    }
                }
                Ok(Req::Act { name, verb, reply }) => {
                    let _ = reply.send(act(&conn, &name, verb));
                    any_running = publish(&mut sampler)?;
                }
                Err(RecvTimeoutError::Timeout) => {
                    if !conn.is_alive().unwrap_or(false) {
                        return Err(Error::StreamEnded("libvirtd"));
                    }
                    if live && any_running {
                        any_running = publish(&mut sampler)?;
                    }
                }
                Err(RecvTimeoutError::Disconnected) => return Err(Error::Stopped("helper")),
            }
        }
    })();

    unsafe { sys::virConnectDomainEventDeregisterAny(conn.as_ptr(), callback) };
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cpu_usage() {
        let t0 = Instant::now();
        let t1 = t0 + Duration::from_secs(2);

        assert_eq!(cpu_percent((0, t0), (4_000_000_000, t1), 4), 50.0);
        assert_eq!(cpu_percent((5, t0), (1, t1), 4), -1.0);
        assert_eq!(cpu_percent((0, t0), (100_000_000_000, t1), 1), 100.0);
    }
}
