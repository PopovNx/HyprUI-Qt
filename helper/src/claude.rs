use std::fs;
use std::io::Read;
use std::path::{Component, Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use futures_util::StreamExt;
use inotify::{Inotify, WatchMask};
use serde::{Deserialize, Serialize};
use tokio::sync::watch;

use crate::error::{Error, Result, ResultExt};
use crate::proto::{Topic, settle};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Window {
    pub used: f64,
    #[serde(rename = "resetsAt")]
    pub resets_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Session {
    pub model: String,
    pub project: String,
    #[serde(rename = "contextPct", skip_serializing_if = "Option::is_none")]
    pub context_pct: Option<f64>,
    #[serde(rename = "costUsd", skip_serializing_if = "Option::is_none")]
    pub cost_usd: Option<f64>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
pub struct CachedAccount {
    #[serde(rename = "updatedAt", default)]
    pub updated_at: i64,
    #[serde(rename = "limitsUpdatedAt", default)]
    pub limits_updated_at: i64,
    #[serde(rename = "fiveHour", skip_serializing_if = "Option::is_none")]
    pub five_hour: Option<Window>,
    #[serde(rename = "sevenDay", skip_serializing_if = "Option::is_none")]
    pub seven_day: Option<Window>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub session: Option<Session>,
}

#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct AccountConfig {
    pub id: String,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub color: String,
    #[serde(default)]
    pub config_dir: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct AccountSnapshot {
    id: String,
    name: String,
    color: String,
    exists: bool,
    updated_at: i64,
    limits_updated_at: i64,
    five_hour: Option<Window>,
    seven_day: Option<Window>,
    session: Option<Session>,
}

#[derive(Debug, Serialize)]
struct Snapshot {
    available: bool,
    accounts: Vec<AccountSnapshot>,
}

#[derive(Debug, Default, Deserialize)]
pub struct StatusLinePayload {
    transcript_path: Option<String>,
    model: Option<ModelPayload>,
    workspace: Option<WorkspacePayload>,
    cwd: Option<String>,
    context_window: Option<ContextPayload>,
    cost: Option<CostPayload>,
    rate_limits: Option<RateLimitsPayload>,
}

#[derive(Debug, Deserialize)]
struct ModelPayload {
    display_name: Option<String>,
    id: Option<String>,
}

#[derive(Debug, Deserialize)]
struct WorkspacePayload {
    current_dir: Option<String>,
}

#[derive(Debug, Deserialize)]
struct ContextPayload {
    used_percentage: Option<f64>,
}

#[derive(Debug, Deserialize)]
struct CostPayload {
    total_cost_usd: Option<f64>,
}

#[derive(Debug, Deserialize)]
struct RateLimitsPayload {
    five_hour: Option<RawWindow>,
    seven_day: Option<RawWindow>,
}

#[derive(Debug, Deserialize)]
struct RawWindow {
    used_percentage: f64,
    resets_at: f64,
}

impl RawWindow {
    fn into_window(self) -> Window {
        Window { used: self.used_percentage.clamp(0.0, 100.0), resets_at: self.resets_at.round() as i64 }
    }
}

fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

fn now_epoch() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0)
}

fn cache_dir() -> Result<PathBuf> {
    dirs::cache_dir()
        .map(|d| d.join("hypruiqt/claude"))
        .ok_or(Error::Unavailable("cache directory"))
}

fn expand_tilde(path: &str) -> PathBuf {
    if let Some(rest) = path.strip_prefix("~/")
        && let Some(home) = dirs::home_dir()
    {
        return home.join(rest);
    }
    PathBuf::from(path)
}

fn normalize_path(path: &Path) -> PathBuf {
    let mut out = PathBuf::new();
    for comp in path.components() {
        match comp {
            Component::CurDir => {}
            other => out.push(other.as_os_str()),
        }
    }
    out
}

fn load_configured_accounts() -> Vec<AccountConfig> {
    #[derive(Deserialize)]
    struct PartialConfig {
        #[serde(default)]
        claude: crate::config::ClaudeConfig,
    }

    let Some(path) = dirs::config_dir().map(|d| d.join("hypruiqt/config.json")) else {
        return Vec::new();
    };
    let Ok(raw) = fs::read_to_string(path) else {
        return Vec::new();
    };
    serde_json::from_str::<PartialConfig>(&raw)
        .map(|c| c.claude.accounts)
        .unwrap_or_default()
        .into_iter()
        .filter(|a| valid_id(&a.id))
        .collect()
}

fn match_account_by_prefix(target: &Path, accounts: &[AccountConfig]) -> Option<String> {
    let target_norm = normalize_path(target);
    let target_canon = fs::canonicalize(target).ok();
    accounts
        .iter()
        .filter(|a| valid_id(&a.id) && !a.config_dir.is_empty())
        .filter_map(|a| {
            let expanded = expand_tilde(&a.config_dir);
            let cfg_norm = normalize_path(&expanded);
            let cfg_canon = fs::canonicalize(&expanded).ok();
            let matched = target_norm.starts_with(&cfg_norm)
                || target_canon
                    .as_ref()
                    .zip(cfg_canon.as_ref())
                    .is_some_and(|(t, c)| t.starts_with(c));
            matched.then(|| (cfg_norm.components().count(), a.id.clone()))
        })
        .max_by_key(|(depth, _)| *depth)
        .map(|(_, id)| id)
}

fn match_account_by_dir(target: &Path, accounts: &[AccountConfig]) -> Option<String> {
    let target_norm = normalize_path(target);
    let target_canon = fs::canonicalize(target).ok();
    accounts
        .iter()
        .filter(|a| valid_id(&a.id) && !a.config_dir.is_empty())
        .find(|a| {
            let expanded = expand_tilde(&a.config_dir);
            let cfg_norm = normalize_path(&expanded);
            if target_norm == cfg_norm {
                return true;
            }
            let cfg_canon = fs::canonicalize(&expanded).ok();
            target_canon
                .as_ref()
                .zip(cfg_canon.as_ref())
                .is_some_and(|(t, c)| t == c)
        })
        .map(|a| a.id.clone())
}

fn resolve_account_id(
    cli_id: Option<&str>,
    transcript_path: Option<&str>,
    env_config_dir: Option<&str>,
    accounts: &[AccountConfig],
) -> Option<String> {
    if let Some(tp) = transcript_path.filter(|s| !s.is_empty())
        && let Some(id) = match_account_by_prefix(Path::new(tp), accounts)
    {
        return Some(id);
    }
    if let Some(dir) = env_config_dir.filter(|s| !s.is_empty())
        && let Some(id) = match_account_by_dir(&expand_tilde(dir), accounts)
    {
        return Some(id);
    }
    if let Some(id) = cli_id.filter(|s| valid_id(s)) {
        return Some(id.to_string());
    }
    match_account_by_dir(&expand_tilde("~/.claude"), accounts)
}

fn read_cache(dir: &Path, id: &str) -> Option<CachedAccount> {
    let raw = fs::read_to_string(dir.join(format!("{id}.json"))).ok()?;
    serde_json::from_str(&raw).ok()
}

fn write_cache_atomic(dir: &Path, id: &str, data: &CachedAccount) -> Result<()> {
    fs::create_dir_all(dir)?;
    let target = dir.join(format!("{id}.json"));
    let tmp = dir.join(format!(".{id}.json.{}.tmp", std::process::id()));
    fs::write(&tmp, serde_json::to_vec(data)?)?;
    fs::rename(&tmp, &target)?;
    Ok(())
}

fn extract_session(p: &StatusLinePayload) -> Option<Session> {
    let model = p
        .model
        .as_ref()
        .and_then(|m| m.display_name.as_deref().or(m.id.as_deref()))
        .unwrap_or_default()
        .to_string();
    let dir = p
        .workspace
        .as_ref()
        .and_then(|w| w.current_dir.as_deref())
        .or(p.cwd.as_deref())
        .unwrap_or_default();
    let project = Path::new(dir).file_name().and_then(|n| n.to_str()).unwrap_or_default().to_string();
    let context_pct = p.context_window.as_ref().and_then(|c| c.used_percentage);
    let cost_usd = p.cost.as_ref().and_then(|c| c.total_cost_usd);
    if model.is_empty() && project.is_empty() && context_pct.is_none() && cost_usd.is_none() {
        return None;
    }
    Some(Session { model, project, context_pct, cost_usd })
}

pub fn merge_statusline(payload: StatusLinePayload, now: i64, prev: Option<CachedAccount>) -> CachedAccount {
    let mut next = prev.unwrap_or_default();
    next.updated_at = now;

    if let Some(session) = extract_session(&payload) {
        next.session = Some(session);
    }

    if let Some(rl) = payload.rate_limits {
        let mut got_limits = false;
        if let Some(w) = rl.five_hour {
            next.five_hour = Some(w.into_window());
            got_limits = true;
        }
        if let Some(w) = rl.seven_day {
            next.seven_day = Some(w.into_window());
            got_limits = true;
        }
        if got_limits {
            next.limits_updated_at = now;
        }
    }

    next
}

pub fn run_hook(cli_id: Option<&str>) -> Result<()> {
    if let Some(id) = cli_id
        && !valid_id(id)
    {
        return Err(Error::InvalidInput("account id"));
    }
    let mut raw = String::new();
    std::io::stdin().read_to_string(&mut raw)?;
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Ok(());
    }
    let payload: StatusLinePayload = serde_json::from_str(trimmed).ctx("parse statusLine JSON")?;
    let accounts = load_configured_accounts();
    let env_dir = std::env::var("CLAUDE_CONFIG_DIR").ok();
    let id = resolve_account_id(cli_id, payload.transcript_path.as_deref(), env_dir.as_deref(), &accounts)
        .ok_or(Error::InvalidInput("account id"))?;
    let dir = cache_dir()?;
    let prev = read_cache(&dir, &id);
    let merged = merge_statusline(payload, now_epoch(), prev);
    write_cache_atomic(&dir, &id, &merged)
}

#[derive(Clone)]
pub struct Handle(watch::Sender<Vec<AccountConfig>>);

impl Handle {
    pub fn configure(&self, accounts: Vec<AccountConfig>) {
        let clean: Vec<AccountConfig> = accounts.into_iter().filter(|a| valid_id(&a.id)).collect();
        self.0.send_replace(clean);
    }
}

pub fn spawn(topic: Topic) -> Handle {
    let (tx, rx) = watch::channel(Vec::new());
    crate::proto::supervise("claude", topic.clone(), move || run(topic.clone(), rx.clone()));
    Handle(tx)
}

fn build_snapshot(dir: &Path, accounts: &[AccountConfig]) -> Snapshot {
    let list: Vec<AccountSnapshot> = accounts
        .iter()
        .map(|acc| {
            let exists = !acc.config_dir.is_empty() && expand_tilde(&acc.config_dir).exists();
            let cached = read_cache(dir, &acc.id).unwrap_or_default();
            AccountSnapshot {
                id: acc.id.clone(),
                name: acc.name.clone(),
                color: acc.color.clone(),
                exists,
                updated_at: cached.updated_at,
                limits_updated_at: cached.limits_updated_at,
                five_hour: cached.five_hour,
                seven_day: cached.seven_day,
                session: cached.session,
            }
        })
        .collect();
    let available = list.iter().any(|a| a.exists);
    Snapshot { available, accounts: list }
}

async fn run(topic: Topic, mut accounts_rx: watch::Receiver<Vec<AccountConfig>>) -> Result<()> {
    let dir = cache_dir()?;
    fs::create_dir_all(&dir).with_ctx(|| format!("create {}", dir.display()))?;

    let inotify = Inotify::init().ctx("inotify init")?;
    inotify
        .watches()
        .add(&dir, WatchMask::CLOSE_WRITE | WatchMask::MOVED_TO | WatchMask::DELETE | WatchMask::CREATE)
        .with_ctx(|| format!("watch {}", dir.display()))?;
    let mut events = inotify.into_event_stream([0u8; 4096])?;

    loop {
        let accounts = accounts_rx.borrow_and_update().clone();
        topic.set(build_snapshot(&dir, &accounts));

        tokio::select! {
            ev = events.next() => {
                ev.ok_or(Error::StreamEnded("inotify"))??;
                settle(&mut events, Duration::from_millis(100), "inotify").await?;
            }
            res = accounts_rx.changed() => {
                if res.is_err() {
                    return Ok(());
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn parses_full_statusline_and_preserves_limits_when_omitted() {
        let payload: StatusLinePayload = serde_json::from_value(json!({
            "model": { "display_name": "Claude Opus 4.7 (1M context)" },
            "workspace": { "current_dir": "/home/user/code/hypruiqt" },
            "context_window": { "used_percentage": 24.5 },
            "cost": { "total_cost_usd": 0.42 },
            "rate_limits": {
                "five_hour": { "used_percentage": 42.0, "resets_at": 1781600400 },
                "seven_day": { "used_percentage": 18.5, "resets_at": 1782108000 }
            }
        }))
        .unwrap();
        let first = merge_statusline(payload, 1000, None);
        assert_eq!(first.updated_at, 1000);
        assert_eq!(first.limits_updated_at, 1000);
        assert_eq!(first.five_hour, Some(Window { used: 42.0, resets_at: 1781600400 }));
        assert_eq!(first.seven_day, Some(Window { used: 18.5, resets_at: 1782108000 }));
        assert_eq!(
            first.session,
            Some(Session {
                model: "Claude Opus 4.7 (1M context)".into(),
                project: "hypruiqt".into(),
                context_pct: Some(24.5),
                cost_usd: Some(0.42),
            })
        );

        let bare: StatusLinePayload = serde_json::from_value(json!({
            "model": { "display_name": "Claude Sonnet 4.6" },
            "workspace": { "current_dir": "/home/user/code/work" },
            "context_window": { "used_percentage": 5.0 }
        }))
        .unwrap();
        let second = merge_statusline(bare, 2000, Some(first));
        assert_eq!(second.updated_at, 2000);
        assert_eq!(second.limits_updated_at, 1000);
        assert_eq!(second.five_hour, Some(Window { used: 42.0, resets_at: 1781600400 }));
        assert_eq!(second.session.as_ref().unwrap().project, "work");
        assert_eq!(second.session.as_ref().unwrap().model, "Claude Sonnet 4.6");
    }

    #[test]
    fn cache_roundtrip_and_snapshot() {
        let tmp = tempfile::tempdir().unwrap();
        let cfg_dir = tmp.path().join("dot-claude");
        fs::create_dir_all(&cfg_dir).unwrap();

        let data = CachedAccount {
            updated_at: 500,
            limits_updated_at: 500,
            five_hour: Some(Window { used: 65.0, resets_at: 9999 }),
            seven_day: None,
            session: None,
        };
        write_cache_atomic(tmp.path(), "personal", &data).unwrap();
        assert_eq!(read_cache(tmp.path(), "personal"), Some(data));

        let snap = build_snapshot(
            tmp.path(),
            &[
                AccountConfig { id: "personal".into(), name: "Personal".into(), color: "purple".into(), config_dir: cfg_dir.to_string_lossy().into() },
                AccountConfig { id: "work".into(), name: "Work".into(), color: "blue".into(), config_dir: tmp.path().join("missing").to_string_lossy().into() },
            ],
        );
        assert!(snap.available);
        assert_eq!(snap.accounts.len(), 2);
        assert!(snap.accounts[0].exists);
        assert_eq!(snap.accounts[0].five_hour.as_ref().unwrap().used, 65.0);
        assert!(!snap.accounts[1].exists);
    }

    #[test]
    fn rejects_bad_ids() {
        assert!(valid_id("personal"));
        assert!(valid_id("work-1_a"));
        assert!(!valid_id(""));
        assert!(!valid_id("../etc"));
        assert!(!valid_id("a/b"));
    }

    #[test]
    fn resolves_account_from_transcript_and_env_over_cli_id() {
        let accounts = vec![
            AccountConfig { id: "work".into(), name: "Work".into(), color: "blue".into(), config_dir: "/home/u/.claude".into() },
            AccountConfig { id: "personal".into(), name: "Personal".into(), color: "purple".into(), config_dir: "/home/u/.claude-alt".into() },
        ];

        assert_eq!(
            resolve_account_id(
                Some("work"),
                Some("/home/u/.claude-alt/projects/-home-u/session.jsonl"),
                Some("/home/u/.claude-alt"),
                &accounts,
            ),
            Some("personal".into()),
        );

        assert_eq!(
            resolve_account_id(Some("work"), None, Some("/home/u/.claude-alt/"), &accounts),
            Some("personal".into()),
        );

        assert_eq!(
            resolve_account_id(
                Some("personal"),
                Some("/home/u/.claude/projects/-etc-nixos/session.jsonl"),
                None,
                &accounts,
            ),
            Some("work".into()),
        );

        assert_eq!(resolve_account_id(Some("personal"), None, None, &accounts), Some("personal".into()));

        assert_eq!(
            resolve_account_id(None, Some("/home/u/.claude-alt/projects/p/s.jsonl"), None, &accounts),
            Some("personal".into()),
        );
    }
}
