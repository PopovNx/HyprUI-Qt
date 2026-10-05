use std::process::Stdio;

use process_wrap::tokio::{CommandWrap, ProcessSession};
use wl_clipboard_rs::copy::{MimeType, Options, Source};

use crate::config::HelperConfig;
use crate::error::{Error, Result, ResultExt};
use crate::units::Scope;

pub fn spawn_detached(argv: &[String]) -> Result<()> {
    let (program, args) = argv.split_first().ok_or(Error::InvalidInput("empty command"))?;
    if program.is_empty() {
        return Err(Error::InvalidInput("empty command"));
    }
    let mut wrap = CommandWrap::with_new(program, |cmd| {
        cmd.args(args)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
    });
    wrap.wrap(ProcessSession);
    let mut child = wrap.spawn().with_ctx(|| format!("spawn {program}"))?;
    tokio::spawn(async move {
        let _ = child.wait().await;
    });
    Ok(())
}

fn open_in_terminal(cfg: &HelperConfig, title: &str, mut argv: Vec<String>) -> Result<()> {
    let mut full: Vec<String> = cfg
        .terminal
        .iter()
        .map(|a| if a == "{title}" { title.to_string() } else { a.clone() })
        .collect();
    if full.is_empty() {
        return Err(Error::InvalidInput("terminal command"));
    }
    full.append(&mut argv);
    spawn_detached(&full)
}

pub fn open_system_monitor(cfg: &HelperConfig) -> Result<()> {
    spawn_detached(&cfg.system_monitor)
}

pub fn open_vm_console(cfg: &HelperConfig, name: &str) -> Result<()> {
    if name.is_empty() {
        return Err(Error::InvalidInput("vm name"));
    }
    let argv: Vec<String> = cfg
        .vm_console
        .iter()
        .map(|a| if a == "{name}" { name.to_string() } else { a.clone() })
        .collect();
    spawn_detached(&argv)
}

pub fn open_docker_logs(cfg: &HelperConfig, name: &str) -> Result<()> {
    if name.is_empty() {
        return Err(Error::InvalidInput("container name"));
    }
    let argv: Vec<String> = cfg
        .docker_logs
        .iter()
        .map(|a| if a == "{name}" { name.to_string() } else { a.clone() })
        .collect();
    open_in_terminal(cfg, &format!("docker logs: {name}"), argv)
}

pub fn open_unit_logs(cfg: &HelperConfig, name: &str, scope: Scope) -> Result<()> {
    if name.is_empty() {
        return Err(Error::InvalidInput("unit name"));
    }
    let mut argv = cfg.journal_logs.clone();
    match scope {
        Scope::User => {
            argv.push("--user-unit".into());
            argv.push(name.to_string());
        }
        Scope::System => {
            argv.push("-u".into());
            argv.push(name.to_string());
        }
    }
    open_in_terminal(cfg, &format!("journal: {name}"), argv)
}

pub async fn copy_clipboard(text: String) -> Result<()> {
    if text.is_empty() {
        return Ok(());
    }
    let prepared = tokio::task::spawn_blocking(move || {
        let mut opts = Options::new();
        opts.foreground(true);
        opts.prepare_copy(Source::Bytes(text.into_bytes().into()), MimeType::Autodetect)
    })
    .await??;

    std::thread::Builder::new()
        .name("wl-clipboard".into())
        .spawn(move || {
            let _ = prepared.serve();
        })
        .ctx("spawn clipboard thread")?;
    Ok(())
}
