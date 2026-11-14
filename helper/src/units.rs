use std::time::Duration;

use futures_util::{StreamExt, stream};
use serde::{Deserialize, Serialize};
use serde_json::json;
use tokio::sync::watch;
use zbus::{Connection, MatchRule, MessageStream, OwnedObjectPath, proxy};

use crate::error::{Error, Result, ResultExt};
use crate::proto::{Topic, settle};

#[proxy(interface = "org.freedesktop.systemd1.Manager", default_service = "org.freedesktop.systemd1", default_path = "/org/freedesktop/systemd1")]
trait Manager {
    fn subscribe(&self) -> zbus::Result<()>;
    #[allow(clippy::type_complexity)]
    fn list_units_filtered(
        &self,
        states: &[&str],
    ) -> zbus::Result<Vec<(String, String, String, String, String, String, OwnedObjectPath, u32, String, OwnedObjectPath)>>;

    #[zbus(allow_interactive_auth)]
    fn restart_unit(&self, name: &str, mode: &str) -> zbus::Result<OwnedObjectPath>;
    #[zbus(allow_interactive_auth)]
    fn reset_failed_unit(&self, name: &str) -> zbus::Result<()>;
}

#[derive(Debug, Clone, Copy, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Scope {
    System,
    User,
}

#[derive(Debug, Serialize, PartialEq)]
pub struct Unit {
    pub name: String,
    pub description: String,

    pub scope: &'static str,
}

#[derive(Clone)]
pub struct Handle(watch::Receiver<Option<(Connection, Connection)>>);

pub fn spawn(topic: Topic) -> Handle {
    let (tx, rx) = watch::channel(None);
    crate::proto::supervise("units", topic.clone(), move || run(topic.clone(), tx.clone()));
    Handle(rx)
}

async fn failed(conn: &Connection, scope: &'static str) -> Result<Vec<Unit>> {
    let units = ManagerProxy::new(conn).await?.list_units_filtered(&["failed"]).await?;
    Ok(units.into_iter().map(|u| Unit { name: u.0, description: u.1, scope }).collect())
}

async fn watch_bus(conn: &Connection) -> Result<impl futures_util::Stream<Item = zbus::Result<zbus::Message>> + use<>> {
    ManagerProxy::new(conn).await?.subscribe().await?;
    let state = MatchRule::builder()
        .msg_type(zbus::message::Type::Signal)
        .interface("org.freedesktop.DBus.Properties")
        .member("PropertiesChanged")
        .path_namespace("/org/freedesktop/systemd1/unit")
        .arg(0, "org.freedesktop.systemd1.Unit")
        .build()?;
    let removed = MatchRule::builder()
        .msg_type(zbus::message::Type::Signal)
        .interface("org.freedesktop.systemd1.Manager")
        .member("UnitRemoved")
        .build()?;
    Ok(stream::select(
        MessageStream::for_match_rule(state, conn, None).await?,
        MessageStream::for_match_rule(removed, conn, None).await?,
    ))
}

async fn run(topic: Topic, slot: watch::Sender<Option<(Connection, Connection)>>) -> Result<()> {
    let system = Connection::system().await.ctx("system bus")?;
    let user = Connection::session().await.ctx("session bus")?;
    let mut signals = stream::select(watch_bus(&system).await?, watch_bus(&user).await?);
    slot.send_replace(Some((system.clone(), user.clone())));

    let result: Result<()> = async {
        loop {
            let mut units = failed(&system, "system").await?;
            units.extend(failed(&user, "user").await?);
            topic.set(json!({ "available": true, "failed": units }));

            signals.next().await.ok_or(Error::StreamEnded("D-Bus"))??;

            settle(&mut signals, Duration::from_millis(300), "D-Bus").await?;
        }
    }
    .await;
    slot.send_replace(None);
    result
}

impl Handle {
    fn conn(&self, scope: Scope) -> Result<Connection> {
        let guard = self.0.borrow();
        let (system, user) = guard.as_ref().ok_or(Error::Unavailable("systemd"))?;
        Ok(match scope {
            Scope::User => user.clone(),
            Scope::System => system.clone(),
        })
    }

    pub async fn restart(&self, unit: &str, scope: Scope) -> Result<()> {
        let conn = self.conn(scope)?;

        ManagerProxy::new(&conn).await?.restart_unit(unit, "replace").await?;
        Ok(())
    }

    pub async fn reset(&self, unit: &str, scope: Scope) -> Result<()> {
        let conn = self.conn(scope)?;
        ManagerProxy::new(&conn).await?.reset_failed_unit(unit).await?;
        Ok(())
    }
}
