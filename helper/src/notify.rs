use std::collections::HashMap;

use serde::Deserialize;
use zbus::{Connection, Variant, proxy};

use crate::error::{Result, ResultExt};

#[proxy(
    interface = "org.freedesktop.Notifications",
    default_service = "org.freedesktop.Notifications",
    default_path = "/org/freedesktop/Notifications"
)]
trait Notifications {
    #[allow(clippy::too_many_arguments)]
    fn notify(
        &self,
        app_name: &str,
        replaces_id: u32,
        app_icon: &str,
        summary: &str,
        body: &str,
        actions: &[&str],
        hints: HashMap<&str, Variant<'_>>,
        expire_timeout: i32,
    ) -> zbus::Result<u32>;
}

#[derive(Debug, Clone, Copy, Default, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Urgency {
    Low = 0,
    #[default]
    Normal = 1,
    Critical = 2,
}

#[derive(Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Params {
    #[serde(default)]
    pub app: String,
    pub summary: String,
    #[serde(default)]
    pub body: String,
    #[serde(default)]
    pub icon: String,
    #[serde(default)]
    pub urgency: Urgency,
    #[serde(default = "default_timeout")]
    pub timeout_ms: i32,
}

fn default_timeout() -> i32 {
    -1
}

pub async fn send(p: Params) -> Result<u32> {
    let conn = Connection::session().await.ctx("session bus")?;
    let proxy = NotificationsProxy::new(&conn).await?;
    let hints = HashMap::from([("urgency", Variant::from(p.urgency as u8))]);
    let id = proxy
        .notify(&p.app, 0, &p.icon, &p.summary, &p.body, &[], hints, p.timeout_ms)
        .await?;
    Ok(id)
}
