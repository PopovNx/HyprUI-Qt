use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;

use bollard::Docker;
use bollard::models::ContainerSummary;
use bollard::query_parameters::{EventsOptions, ListContainersOptions};
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use tokio::sync::Notify;

use crate::error::{Error, Result, ResultExt};
use crate::proto::{Topic, settle};

#[derive(Debug, Clone, Copy, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Action {
    Start,
    Stop,
    Restart,
}

#[derive(Debug, Serialize, PartialEq)]
pub struct Container {
    pub id: String,
    pub name: String,

    pub stack: String,
    pub service: String,
    pub image: String,
    pub state: String,

    pub status: String,
    pub running: bool,

    pub health: String,
}

#[derive(Serialize)]
struct Snapshot {
    available: bool,
    containers: Vec<Container>,
}

#[derive(Clone)]
pub struct Handle(Arc<Notify>);

impl Handle {
    pub fn refresh(&self) {
        self.0.notify_one();
    }

    pub async fn act(&self, id: &str, verb: Action) -> Result<()> {
        let docker = Docker::connect_with_socket_defaults()?;
        match verb {
            Action::Start => drop(docker.start_container(id, None).await?),
            Action::Stop => drop(docker.stop_container(id, None).await?),
            Action::Restart => docker.restart_container(id, None).await?,
        }
        Ok(())
    }
}

pub fn spawn(topic: Topic) -> Handle {
    let refresh = Arc::new(Notify::new());
    let handle = Handle(refresh.clone());
    crate::proto::supervise("docker", topic.clone(), move || run(topic.clone(), refresh.clone()));
    handle
}

async fn run(topic: Topic, refresh: Arc<Notify>) -> Result<()> {
    if std::env::var_os("DOCKER_HOST").is_none() && !std::path::Path::new("/var/run/docker.sock").exists() {
        return Err(Error::Missing);
    }
    let docker = Docker::connect_with_socket_defaults()?;
    let filters = HashMap::from([("type".to_string(), vec!["container".to_string()])]);

    let mut events = docker.events(Some(EventsOptions { filters: Some(filters), ..Default::default() }));
    docker.ping().await.ctx("docker daemon")?;

    loop {
        let list = docker
            .list_containers(Some(ListContainersOptions { all: true, ..Default::default() }))
            .await?;
        let mut containers: Vec<Container> = list.into_iter().map(container).collect();
        containers.sort_by(|a, b| a.name.cmp(&b.name));
        topic.set(Snapshot { available: true, containers });

        tokio::select! {
            ev = events.next() => {
                ev.ok_or(Error::StreamEnded("docker event"))??;

                settle(&mut events, Duration::from_millis(150), "docker event").await?;
            }
            _ = refresh.notified() => {}
        }
    }
}

fn container(raw: ContainerSummary) -> Container {
    let id = raw.id.unwrap_or_default();
    let labels = raw.labels.unwrap_or_default();
    let name = raw
        .names
        .and_then(|n| n.into_iter().next())
        .map(|n| n.trim_start_matches('/').to_string())
        .unwrap_or_else(|| id.chars().take(12).collect());
    let state = raw.state.map(|s| s.to_string()).unwrap_or_default();
    Container {
        stack: labels.get("com.docker.compose.project").cloned().unwrap_or_default(),
        service: labels.get("com.docker.compose.service").cloned().unwrap_or_else(|| name.clone()),
        image: raw.image.unwrap_or_default(),
        status: raw.status.unwrap_or_default(),
        running: state == "running",
        health: raw.health.and_then(|h| h.status).map(|s| s.to_string()).filter(|s| s != "none").unwrap_or_default(),
        state,
        name,
        id,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_compose_labels() {
        let raw: ContainerSummary = serde_json::from_value(serde_json::json!({
            "Id": "abcdef0123456789",
            "Names": ["/media-jellyfin-1"],
            "Image": "jellyfin/jellyfin",
            "State": "running",
            "Status": "Up 2 hours",
            "Labels": {"com.docker.compose.project": "media", "com.docker.compose.service": "jellyfin"}
        }))
        .unwrap();
        let c = container(raw);
        assert_eq!((c.name.as_str(), c.stack.as_str(), c.service.as_str()), ("media-jellyfin-1", "media", "jellyfin"));
        assert!(c.running);

        let bare: ContainerSummary = serde_json::from_value(serde_json::json!({"Id": "abcdef0123456789", "State": "exited"})).unwrap();
        let c = container(bare);
        assert_eq!((c.name.as_str(), c.stack.as_str(), c.service.as_str()), ("abcdef012345", "", "abcdef012345"));
        assert!(!c.running);
    }
}
