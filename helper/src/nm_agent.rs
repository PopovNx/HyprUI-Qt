use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use bitflags::bitflags;
use serde::Serialize;
use serde_json::json;
use tokio::sync::oneshot;
use zbus::{OwnedObjectPath, OwnedVariant, Variant, proxy};

use crate::error::Error;
use crate::proto::Topic;

pub const PATH: &str = "/org/freedesktop/NetworkManager/SecretAgent";
const IDENTIFIER: &str = "org.hypruiqt.shell";

bitflags! {

    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    pub struct GetSecretsFlags: u32 {
        const ALLOW_INTERACTION = 0x1;
        const REQUEST_NEW       = 0x2;
    }

    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    struct Capabilities: u32 {
        const VPN_HINTS = 0x1;
    }
}

#[proxy(interface = "org.freedesktop.NetworkManager.AgentManager", default_service = "org.freedesktop.NetworkManager", default_path = "/org/freedesktop/NetworkManager/AgentManager")]
trait AgentManager {
    fn register_with_capabilities(&self, identifier: &str, capabilities: u32) -> zbus::Result<()>;
}

pub async fn register(conn: &zbus::Connection) -> zbus::Result<()> {
    AgentManagerProxy::new(conn).await?.register_with_capabilities(IDENTIFIER, Capabilities::VPN_HINTS.bits()).await
}

pub type Settings = HashMap<String, HashMap<String, OwnedVariant>>;

#[derive(Debug, zbus::DBusError)]
#[zbus(prefix = "org.freedesktop.NetworkManager.SecretAgent")]
pub enum AgentError {
    #[zbus(error)]
    ZBus(zbus::Error),
    NoSecrets(String),
    UserCanceled(String),
    AgentCanceled(String),
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Field {
    pub key: String,
    pub label: String,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Prompt {
    pub id: String,

    pub name: String,
    pub uuid: String,

    pub kind: &'static str,
    pub setting: String,
    pub fields: Vec<Field>,

    pub retry: bool,
    pub message: String,
}

pub enum Answer {
    Secrets(HashMap<String, String>),
    Cancel,
}

struct Pending {
    prompt: Prompt,
    path: OwnedObjectPath,
    tx: oneshot::Sender<Answer>,
}

#[derive(Default)]
struct Inner {
    next: u64,
    pending: Vec<Pending>,
}

#[derive(Clone)]
pub struct Prompts {
    inner: Arc<Mutex<Inner>>,
    topic: Topic,
}

impl Prompts {
    pub fn new(topic: Topic) -> Self {
        let p = Prompts { inner: Arc::default(), topic };
        p.publish(&p.inner.lock().unwrap_or_else(|e| e.into_inner()));
        p
    }

    fn publish(&self, inner: &Inner) {
        let requests: Vec<&Prompt> = inner.pending.iter().map(|p| &p.prompt).collect();
        self.topic.set(json!({ "requests": requests }));
    }

    fn add(&self, mut prompt: Prompt, path: OwnedObjectPath) -> oneshot::Receiver<Answer> {
        let (tx, rx) = oneshot::channel();
        let mut inner = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        inner.next += 1;
        prompt.id = format!("s{}", inner.next);
        inner.pending.push(Pending { prompt, path, tx });
        self.publish(&inner);
        rx
    }

    fn take(&self, pred: impl Fn(&Pending) -> bool) -> Vec<Pending> {
        let mut inner = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        let (taken, kept) = std::mem::take(&mut inner.pending).into_iter().partition(pred);
        inner.pending = kept;
        self.publish(&inner);
        taken
    }

    pub fn answer(&self, id: &str, answer: Answer) -> crate::error::Result<()> {
        let pending = self.take(|p| p.prompt.id == id).pop().ok_or(Error::NotFound("request"))?;

        let _ = pending.tx.send(answer);
        Ok(())
    }

    fn cancel(&self, path: Option<&OwnedObjectPath>, setting: Option<&str>) {
        self.take(|p| path.is_none_or(|x| &p.path == x) && setting.is_none_or(|s| p.prompt.setting == s));
    }

    pub fn clear(&self) {
        self.cancel(None, None);
    }
}

pub struct Agent(pub Prompts);

#[zbus::interface(name = "org.freedesktop.NetworkManager.SecretAgent")]
impl Agent {
    async fn get_secrets(
        &self,
        connection: Settings,
        connection_path: OwnedObjectPath,
        setting_name: String,
        hints: Vec<String>,
        flags: u32,
    ) -> Result<Settings, AgentError> {
        let flags = GetSecretsFlags::from_bits_truncate(flags);
        if !flags.contains(GetSecretsFlags::ALLOW_INTERACTION) {
            return Err(AgentError::NoSecrets("interaction not allowed".into()));
        }
        let prompt = describe(&connection, &setting_name, &hints, flags)
            .ok_or_else(|| AgentError::NoSecrets(format!("cannot ask for {setting_name} secrets")))?;
        eprintln!("[nm-agent] secrets requested for {:?} ({setting_name})", prompt.name);
        match self.0.add(prompt, connection_path).await {
            Ok(Answer::Secrets(values)) => Ok(secrets_reply(&setting_name, values)?),
            Ok(Answer::Cancel) => Err(AgentError::UserCanceled("cancelled by user".into())),
            Err(_) => Err(AgentError::AgentCanceled("request dropped".into())),
        }
    }

    async fn cancel_get_secrets(&self, connection_path: OwnedObjectPath, setting_name: String) {
        self.0.cancel(Some(&connection_path), Some(&setting_name));
    }

    async fn save_secrets(&self, _connection: Settings, _connection_path: OwnedObjectPath) {}

    async fn delete_secrets(&self, _connection: Settings, _connection_path: OwnedObjectPath) {}
}

fn string(settings: &Settings, group: &str, key: &str) -> Option<String> {
    settings.get(group)?.get(key).and_then(|v| String::try_from(v.clone()).ok())
}

fn field(key: &str) -> Field {
    let label = match key {
        "psk" | "password" => "Password".to_string(),
        "wep-key0" => "WEP key".to_string(),
        "pin" => "PIN".to_string(),

        other => {
            let spaced = other.replace(['-', '_'], " ");
            let mut chars = spaced.chars();
            chars.next().map(|c| c.to_uppercase().chain(chars).collect()).unwrap_or_default()
        }
    };
    Field { key: key.to_string(), label }
}

pub fn describe(connection: &Settings, setting: &str, hints: &[String], flags: GetSecretsFlags) -> Option<Prompt> {
    let nm_type = string(connection, "connection", "type").unwrap_or_default();
    let kind = match nm_type.as_str() {
        "802-11-wireless" => "wifi",
        "vpn" | "wireguard" => "vpn",
        "802-3-ethernet" => "wired",
        _ => "other",
    };
    let mut message = String::new();
    let keys: Vec<String> = match setting {
        "802-11-wireless-security" => match string(connection, setting, "key-mgmt").as_deref() {
            Some("wpa-psk" | "sae") => vec!["psk".into()],
            Some("none") => vec!["wep-key0".into()],
            _ => return None,
        },
        "802-1x" | "pppoe" | "gsm" | "cdma" => vec!["password".into()],
        "vpn" => {
            let mut keys = Vec::new();
            for hint in hints {
                match hint.strip_prefix("x-vpn-message:") {
                    Some(m) => message = m.to_string(),
                    None => keys.push(hint.clone()),
                }
            }
            if keys.is_empty() {
                keys.push("password".into());
            }
            keys
        }
        _ if !hints.is_empty() => hints.to_vec(),
        _ => return None,
    };
    Some(Prompt {
        id: String::new(),
        name: string(connection, "connection", "id").unwrap_or_default(),
        uuid: string(connection, "connection", "uuid").unwrap_or_default(),
        kind,
        setting: setting.to_string(),
        fields: keys.iter().map(|k| field(k)).collect(),
        retry: flags.contains(GetSecretsFlags::REQUEST_NEW),
        message,
    })
}

pub fn secrets_reply(setting: &str, values: HashMap<String, String>) -> zbus::Result<Settings> {
    let mut group: HashMap<String, OwnedVariant> = HashMap::new();
    if setting == "vpn" {
        group.insert("secrets".into(), OwnedVariant::try_from(Variant::from(values))?);
    } else {
        for (k, v) in values {
            group.insert(k, OwnedVariant::try_from(Variant::from(v))?);
        }
    }
    Ok(HashMap::from([(setting.to_string(), group)]))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn settings(groups: &[(&str, &[(&str, &str)])]) -> Settings {
        groups
            .iter()
            .map(|(g, kv)| {
                let kv = kv.iter().map(|(k, v)| (k.to_string(), OwnedVariant::try_from(Variant::from(v.to_string())).unwrap())).collect();
                (g.to_string(), kv)
            })
            .collect()
    }

    #[test]
    fn wifi_psk() {
        let c = settings(&[
            ("connection", &[("id", "Home"), ("uuid", "u1"), ("type", "802-11-wireless")]),
            ("802-11-wireless-security", &[("key-mgmt", "sae")]),
        ]);
        let p = describe(&c, "802-11-wireless-security", &[], GetSecretsFlags::ALLOW_INTERACTION | GetSecretsFlags::REQUEST_NEW).unwrap();
        assert_eq!((p.name.as_str(), p.kind, p.retry), ("Home", "wifi", true));
        assert_eq!(p.fields, vec![Field { key: "psk".into(), label: "Password".into() }]);

        let enterprise = settings(&[
            ("connection", &[("type", "802-11-wireless")]),
            ("802-11-wireless-security", &[("key-mgmt", "wpa-eap")]),
        ]);
        assert!(describe(&enterprise, "802-11-wireless-security", &[], GetSecretsFlags::ALLOW_INTERACTION).is_none());
    }

    #[test]
    fn vpn_hints() {
        let c = settings(&[("connection", &[("id", "Work"), ("type", "vpn")])]);
        let hints = vec!["x-vpn-message:Enter your OTP".to_string(), "password".to_string(), "otp".to_string()];
        let p = describe(&c, "vpn", &hints, GetSecretsFlags::ALLOW_INTERACTION).unwrap();
        assert_eq!(p.message, "Enter your OTP");
        assert_eq!(p.fields.iter().map(|f| f.key.as_str()).collect::<Vec<_>>(), ["password", "otp"]);
        assert_eq!(p.fields[1].label, "Otp");
        assert_eq!(field("cert-pass").label, "Cert pass");
        assert!(!p.retry);
    }

    #[test]
    fn reply_shapes() {
        let wifi = secrets_reply("802-11-wireless-security", HashMap::from([("psk".into(), "hunter22".into())])).unwrap();
        assert_eq!(String::try_from(wifi["802-11-wireless-security"]["psk"].clone()).unwrap(), "hunter22");

        let vpn = secrets_reply("vpn", HashMap::from([("password".into(), "pw".into())])).unwrap();
        let inner: HashMap<String, String> = HashMap::try_from(vpn["vpn"]["secrets"].clone()).unwrap();
        assert_eq!(inner["password"], "pw");
    }

    #[test]
    fn prompts_lifecycle() {
        let rt = tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
        rt.block_on(async {
            let out = crate::proto::Out::spawn();
            let prompts = Prompts::new(out.topic("secrets"));
            let path = OwnedObjectPath::try_from("/org/freedesktop/NetworkManager/Settings/1").unwrap();
            let prompt = Prompt {
                id: String::new(),
                name: "Home".into(),
                uuid: "u".into(),
                kind: "wifi",
                setting: "802-11-wireless-security".into(),
                fields: vec![field("psk")],
                retry: false,
                message: String::new(),
            };
            let rx = prompts.add(prompt.clone(), path.clone());
            prompts.answer("s1", Answer::Secrets(HashMap::from([("psk".into(), "x".into())]))).unwrap();
            assert!(matches!(rx.await, Ok(Answer::Secrets(_))));
            assert!(prompts.answer("s1", Answer::Cancel).is_err());

            let rx = prompts.add(prompt, path.clone());
            prompts.cancel(Some(&path), Some("802-11-wireless-security"));
            assert!(rx.await.is_err());
            assert!(prompts.inner.lock().unwrap().pending.is_empty());
        });
    }
}
