use std::io;

use thiserror::Error;

pub type Result<T> = std::result::Result<T, Error>;

#[derive(Debug, Error)]
pub enum Error {
    #[error("unknown command {0}")]
    UnknownCommand(String),

    #[error("invalid arguments: {0}")]
    InvalidArgs(#[source] serde_json::Error),

    #[error("{0} is not available")]
    Unavailable(&'static str),

    #[error("not installed")]
    Missing,

    #[error("timed out")]
    Timeout,

    #[error("{0} stream ended")]
    StreamEnded(&'static str),

    #[error("{0} restarted")]
    Restarted(&'static str),

    #[error("{0} stopped")]
    Stopped(&'static str),

    #[error("no such {0}")]
    NotFound(&'static str),

    #[error("invalid {0}")]
    InvalidInput(&'static str),

    #[error("managed outside NetworkManager")]
    ExternalManaged,

    #[error("not active")]
    NotActive,

    #[error("HTTP {0}")]
    HttpStatus(u16),

    #[error("{context}: {source}")]
    Context {
        context: String,
        #[source]
        source: Box<Error>,
    },

    #[error("{0}")]
    Dbus(String),

    #[error("{0}")]
    Message(String),

    #[error(transparent)]
    Io(#[from] io::Error),

    #[error(transparent)]
    Json(#[from] serde_json::Error),

    #[error(transparent)]
    Docker(#[from] bollard::errors::Error),

    #[error(transparent)]
    Sysinfo(#[from] sysinfo::Error),

    #[error(transparent)]
    Http(reqwest::Error),

    #[error(transparent)]
    Clipboard(#[from] wl_clipboard_rs::copy::Error),

    #[error(transparent)]
    Join(#[from] tokio::task::JoinError),

    #[cfg(feature = "libvirt")]
    #[error("{0}")]
    Libvirt(String),
}

impl Error {

    pub fn http(code: u16, body: &[u8]) -> Self {
        let text = String::from_utf8_lossy(body);
        let text = text.trim();
        if text.is_empty() { Self::HttpStatus(code) } else { Self::Message(text.to_string()) }
    }
}

impl From<reqwest::Error> for Error {
    fn from(e: reqwest::Error) -> Self {
        if e.is_timeout() { Self::Timeout } else { Self::Http(e.without_url()) }
    }
}

impl From<zbus::Error> for Error {
    fn from(e: zbus::Error) -> Self {
        use zbus::DBusError;
        let msg = match e {
            zbus::Error::MethodError(_, Some(msg), _) => msg,
            zbus::Error::FDO(e) => e.description().map(str::to_string).unwrap_or_else(|| e.name().to_string()),
            other => {
                let text = other.to_string();
                match text.split_once(": ") {
                    Some((name, rest)) if name.starts_with("org.freedesktop.") => rest.to_string(),
                    _ => text,
                }
            }
        };
        Self::Dbus(msg)
    }
}

impl From<zbus::fdo::Error> for Error {
    fn from(e: zbus::fdo::Error) -> Self {
        use zbus::DBusError;
        Self::Dbus(e.description().map(str::to_string).unwrap_or_else(|| e.name().to_string()))
    }
}

#[cfg(feature = "libvirt")]
impl From<virt::error::Error> for Error {
    fn from(e: virt::error::Error) -> Self {
        Self::Libvirt(e.message().to_string())
    }
}

pub trait ResultExt<T> {
    fn ctx(self, context: impl Into<String>) -> Result<T>;
    fn with_ctx(self, f: impl FnOnce() -> String) -> Result<T>;
}

impl<T, E: Into<Error>> ResultExt<T> for std::result::Result<T, E> {
    fn ctx(self, context: impl Into<String>) -> Result<T> {
        self.map_err(|e| Error::Context { context: context.into(), source: Box::new(e.into()) })
    }

    fn with_ctx(self, f: impl FnOnce() -> String) -> Result<T> {
        self.map_err(|e| Error::Context { context: f(), source: Box::new(e.into()) })
    }
}
