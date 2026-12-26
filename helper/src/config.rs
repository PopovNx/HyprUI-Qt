use serde::Deserialize;
use tokio::sync::watch;

use crate::claude::AccountConfig;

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
pub struct HelperConfig {
    pub battery: BatteryConfig,
    pub claude: ClaudeConfig,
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
