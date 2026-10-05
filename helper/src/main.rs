#![deny(unsafe_code)]

mod battery;
mod camera;
mod claude;
mod config;
mod docker;
mod error;
mod exec;
mod gfx;
mod hyprland;
#[cfg(feature = "libvirt")]
#[allow(unsafe_code)]
mod libvirt;
mod nm;
mod nm_agent;
mod notify;
mod proto;
mod stats;
mod units;
mod vpn;

use std::process::ExitCode;

use clap::{Parser, Subcommand};
use serde_json::{Value, json};
use tokio::io::{AsyncBufReadExt, BufReader};

use crate::error::Result;
use crate::proto::{Command, Msg, Out, RawCommand, Reply, VERSION};

const TOPICS: &[&str] = &["battery", "camera", "claude", "docker", "nm", "secrets", "vm", "sys", "net", "units", "vpn", "gfx"];

#[derive(Parser)]
#[command(name = "hypruiqt-helper", version, about = "Native data helper for hypruiqt")]
struct Cli {
    #[command(subcommand)]
    command: Option<CliCommand>,
}

#[derive(Subcommand)]
enum CliCommand {

    Daemon,

    ClaudeHook {

        id: Option<String>,
    },

    #[command(hide = true)]
    GpuProbe,
}

struct Modules {
    config: config::Store,
    battery: battery::Handle,
    claude: claude::Handle,
    docker: docker::Handle,
    nm: nm::Handle,
    units: units::Handle,
    vpn: vpn::Handle,
    gfx: gfx::Handle,
    #[cfg(feature = "libvirt")]
    vm: libvirt::Handle,
}

async fn dispatch(m: &Modules, cmd: Command) -> Reply {
    match cmd {
        Command::Ping => Ok(Value::String("pong".into())),
        Command::ConfigApply(cfg) => {
            m.claude.configure(cfg.claude.accounts.clone());
            m.config.set(*cfg);
            Ok(Value::Null)
        }
        Command::NotifySend(params) => {
            let id = notify::send(params).await?;
            Ok(json!({ "id": id }))
        }
        Command::ClipboardCopy { text } => {
            exec::copy_clipboard(text).await?;
            Ok(Value::Null)
        }
        Command::SystemMonitor => {
            exec::open_system_monitor(&m.config.get())?;
            Ok(Value::Null)
        }
        Command::HyprlandWorkspace { name } => {
            let mode = m.config.get().hyprland.workspace_dispatch;
            hyprland::switch_workspace(&name, mode).await?;
            Ok(Value::Null)
        }
        Command::BatteryRefresh => {
            m.battery.refresh();
            Ok(Value::Null)
        }
        Command::BatterySetLimit { value } => {
            let cmd = m.config.get().battery.limit_command;
            m.battery.set_limit(&cmd, value).await?;
            Ok(Value::Null)
        }
        Command::DockerRefresh => {
            m.docker.refresh();
            Ok(Value::Null)
        }
        Command::DockerAct { id, verb } => {
            m.docker.act(&id, verb).await?;
            Ok(Value::Null)
        }
        Command::DockerLogs { name } => {
            exec::open_docker_logs(&m.config.get(), &name)?;
            Ok(Value::Null)
        }
        Command::NmUp { uuid } => m.nm.up(&uuid).await,
        Command::NmDown { uuid } => m.nm.down(&uuid).await,
        Command::NmSecrets { request, secrets, cancel } => {
            m.nm.secrets(&request, secrets, cancel)?;
            Ok(Value::Null)
        }
        Command::UnitsRestart { name, scope } => {
            m.units.restart(&name, scope).await?;
            Ok(Value::Null)
        }
        Command::UnitsReset { name, scope } => {
            m.units.reset(&name, scope).await?;
            Ok(Value::Null)
        }
        Command::UnitsLogs { name, scope } => {
            exec::open_unit_logs(&m.config.get(), &name, scope)?;
            Ok(Value::Null)
        }
        Command::VpnLive { up } => {
            m.vpn.set_live(up);
            Ok(Value::Null)
        }
        Command::VpnTailscale { up } => {
            m.vpn.set_tailscale(up).await?;
            Ok(Value::Null)
        }
        Command::VpnWarp { up } => {
            m.vpn.set_warp(up).await?;
            Ok(Value::Null)
        }
        Command::VpnWg { name, up } => {
            m.vpn.set_wg(&name, up).await?;
            Ok(Value::Null)
        }
        Command::GfxRefresh => {
            m.gfx.refresh().await?;
            Ok(Value::Null)
        }
        #[cfg(feature = "libvirt")]
        Command::VmAct { name, verb } => {
            m.vm.act(name, verb).await?;
            Ok(Value::Null)
        }
        #[cfg(feature = "libvirt")]
        Command::VmLive { on } => {
            m.vm.set_live(on);
            Ok(Value::Null)
        }
        #[cfg(feature = "libvirt")]
        Command::VmConsole { name } => {
            exec::open_vm_console(&m.config.get(), &name)?;
            Ok(Value::Null)
        }
    }
}

fn main() -> ExitCode {
    let cli = Cli::parse();
    let result = match cli.command.unwrap_or(CliCommand::Daemon) {
        CliCommand::ClaudeHook { id } => claude::run_hook(id.as_deref()),
        CliCommand::GpuProbe => stats::run_gpu_probe(),
        CliCommand::Daemon => tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(Into::into)
            .and_then(|rt| rt.block_on(run_daemon())),
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("[helper] {e}");
            ExitCode::FAILURE
        }
    }
}

async fn run_daemon() -> Result<()> {
    let out = Out::spawn();
    out.send(Msg::Hello { version: VERSION, topics: TOPICS });

    camera::spawn(out.topic("camera"));
    stats::spawn(out.topic("sys"), out.topic("net"));
    let modules = std::sync::Arc::new(Modules {
        config: config::Store::new(),
        battery: battery::spawn(out.topic("battery")),
        claude: claude::spawn(out.topic("claude")),
        docker: docker::spawn(out.topic("docker")),
        nm: nm::spawn(out.topic("nm"), out.topic("secrets")),
        units: units::spawn(out.topic("units")),
        vpn: vpn::spawn(out.topic("vpn")),
        gfx: gfx::spawn(out.topic("gfx")),
        #[cfg(feature = "libvirt")]
        vm: libvirt::spawn(out.topic("vm")),
    });

    let mut lines = BufReader::new(tokio::io::stdin()).lines();
    while let Some(line) = lines.next_line().await? {
        if line.trim().is_empty() {
            continue;
        }
        let RawCommand { id, cmd, args } = match serde_json::from_str(&line) {
            Ok(c) => c,
            Err(e) => {

                eprintln!("[helper] bad command: {e}");
                continue;
            }
        };
        let parsed = match Command::parse(&cmd, args) {
            Ok(c) => c,
            Err(e) => {
                out.reply(id, Err(e));
                continue;
            }
        };
        let (out, modules) = (out.clone(), modules.clone());
        tokio::spawn(async move { out.reply(id, dispatch(&modules, parsed).await) });
    }
    Ok(())
}
