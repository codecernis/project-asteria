//! Where an app keeps its files.

use std::env;
use std::path::PathBuf;

fn home() -> PathBuf {
    env::home_dir().unwrap_or_default()
}

/// `~/Library/Application Support/<Name>` on a Mac.
#[cfg(target_os = "macos")]
pub fn data(name: &str) -> PathBuf {
    home().join("Library/Application Support").join(name)
}

/// `~/.local/share/<name>` elsewhere. A relative `XDG_DATA_HOME` counts as none, which is the standard's own rule.
#[cfg(not(target_os = "macos"))]
pub fn data(name: &str) -> PathBuf {
    let chosen = env::var_os("XDG_DATA_HOME").map(PathBuf::from).filter(|d| d.is_absolute());
    chosen.unwrap_or_else(|| home().join(".local/share")).join(name.to_lowercase())
}
