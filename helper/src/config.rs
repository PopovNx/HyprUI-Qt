use serde::Deserialize;
use tokio::sync::watch;

use crate::claude::AccountConfig;

#[derive(Debug, Clone, Copy, Default, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum WorkspaceDispatch {
    #[default]
    Lua,
    Standard,
}

#[derive(Debug, Clone, Default, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", default)]
pub struct BatteryConfig {
    pub limit_command: Vec<String>,
}

#[derive(Debug, Clone, Default, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", default)]
pub struct ClaudeConfig {
    pub accounts: Vec<AccountConfig>,
}

#[derive(Debug, Clone, Default, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", default)]
pub struct HyprlandConfig {
    pub workspace_dispatch: WorkspaceDispatch,
}

#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", default)]
pub struct HelperConfig {
    pub battery: BatteryConfig,
    pub claude: ClaudeConfig,
    pub hyprland: HyprlandConfig,
    pub terminal: Vec<String>,
    pub system_monitor: Vec<String>,
    pub vm_console: Vec<String>,
    pub docker_logs: Vec<String>,
    pub journal_logs: Vec<String>,
}

impl Default for HelperConfig {
    fn default() -> Self {
        Self {
            battery: BatteryConfig::default(),
            claude: ClaudeConfig::default(),
            hyprland: HyprlandConfig::default(),
            terminal: vec!["alacritty".into(), "--title".into(), "{title}".into(), "-e".into()],
            system_monitor: vec!["missioncenter".into()],
            vm_console: vec!["virt-viewer".into(), "-c".into(), "qemu:///system".into(), "--wait".into(), "{name}".into()],
            docker_logs: vec!["docker".into(), "logs".into(), "-f".into(), "--tail".into(), "300".into(), "{name}".into()],
            journal_logs: vec!["journalctl".into(), "-b".into(), "-n".into(), "300".into(), "-f".into()],
        }
    }
}

#[derive(Clone)]
pub struct Store(watch::Sender<HelperConfig>);

impl Store {
    pub fn new() -> Self {
        let (tx, _rx) = watch::channel(HelperConfig::default());
        Self(tx)
    }

    pub fn set(&self, cfg: HelperConfig) {
        self.0.send_replace(cfg);
    }

    pub fn get(&self) -> HelperConfig {
        self.0.borrow().clone()
    }
}
