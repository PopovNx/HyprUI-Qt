use std::path::PathBuf;
use std::time::Duration;

use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::UnixStream;

use crate::config::WorkspaceDispatch;
use crate::error::{Error, Result, ResultExt};

const IO_TIMEOUT: Duration = Duration::from_secs(3);

fn socket_path() -> Result<PathBuf> {
    let runtime = dirs::runtime_dir().ok_or(Error::Unavailable("XDG_RUNTIME_DIR"))?;
    let sig = std::env::var("HYPRLAND_INSTANCE_SIGNATURE")
        .ok()
        .filter(|s| !s.is_empty())
        .ok_or(Error::Unavailable("HYPRLAND_INSTANCE_SIGNATURE"))?;
    Ok(runtime.join("hypr").join(sig).join(".socket.sock"))
}

fn format_request(name: &str, mode: WorkspaceDispatch) -> String {
    match mode {
        WorkspaceDispatch::Standard => {
            if let Some(special) = name.strip_prefix("special:") {
                format!("dispatch togglespecialworkspace {special}")
            } else {
                format!("dispatch workspace {name}")
            }
        }
        WorkspaceDispatch::Lua => {
            if let Some(special) = name.strip_prefix("special:") {
                let arg = serde_json::to_string(special).unwrap_or_default();
                format!("repl return hl.dispatch(hl.dsp.workspace.toggle_special({arg}))")
            } else {
                let arg = serde_json::to_string(name).unwrap_or_default();
                format!("repl return hl.dispatch(hl.dsp.focus({{ workspace = {arg} }}))")
            }
        }
    }
}

pub async fn switch_workspace(name: &str, mode: WorkspaceDispatch) -> Result<()> {
    if name.is_empty() {
        return Err(Error::InvalidInput("workspace name"));
    }
    let path = socket_path()?;
    let request = format_request(name, mode);

    tokio::time::timeout(IO_TIMEOUT, async {
        let mut stream = UnixStream::connect(&path).await.ctx("Hyprland IPC socket")?;
        stream.write_all(request.as_bytes()).await?;
        stream.shutdown().await?;
        let mut reply = String::new();
        stream.read_to_string(&mut reply).await?;
        Ok::<(), Error>(())
    })
    .await
    .map_err(|_| Error::Timeout)?
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_standard_and_lua_requests() {
        assert_eq!(format_request("3", WorkspaceDispatch::Standard), "dispatch workspace 3");
        assert_eq!(format_request("special:term", WorkspaceDispatch::Standard), "dispatch togglespecialworkspace term");
        assert_eq!(
            format_request("3", WorkspaceDispatch::Lua),
            r#"repl return hl.dispatch(hl.dsp.focus({ workspace = "3" }))"#
        );
        assert_eq!(
            format_request("special:term", WorkspaceDispatch::Lua),
            r#"repl return hl.dispatch(hl.dsp.workspace.toggle_special("term"))"#
        );
    }
}
