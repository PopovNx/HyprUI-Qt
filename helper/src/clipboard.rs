use wl_clipboard_rs::copy::{MimeType, Options, Source};

use crate::error::{Result, ResultExt};

pub async fn copy(text: String) -> Result<()> {
    if text.is_empty() {
        return Ok(());
    }
    let prepared = tokio::task::spawn_blocking(move || {
        let mut opts = Options::new();
        opts.foreground(true);
        opts.prepare_copy(Source::Bytes(text.into_bytes().into()), MimeType::Autodetect)
    })
    .await??;

    std::thread::Builder::new()
        .name("wl-clipboard".into())
        .spawn(move || {
            let _ = prepared.serve();
        })
        .ctx("spawn clipboard thread")?;
    Ok(())
}
