use std::io::Read;
use std::path::Path;

use procfs::process::{FDTarget, Process, all_processes_with_root};

pub fn holders(proc_root: &Path, held: impl Fn(&Path) -> bool) -> Vec<Process> {
    let Ok(processes) = all_processes_with_root(proc_root) else {
        return Vec::new();
    };
    processes
        .flatten()
        .filter(|p| p.fd().is_ok_and(|fds| fds.flatten().any(|fd| matches!(&fd.target, FDTarget::Path(t) if held(t)))))
        .collect()
}

pub fn comm(process: &Process) -> Option<String> {
    let mut name = String::new();
    process.open_relative("comm").ok()?.read_to_string(&mut name).ok()?;
    Some(name.trim_end().to_string())
}
