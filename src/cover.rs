//! Pick a cover picture and shrink it to a small JPEG with macOS's `sips`.

use crate::epub::{Epub, literal, unzip};
use std::fs;
use std::path::Path;
use std::process::{Command, Stdio};

const LONGEST_SIDE: u32 = 600;
/// Pictures from page content are only a guess, so they must be big enough to be a cover.
const SMALLEST_GUESS: u32 = 150;
/// A book can have hundreds of pictures; don't unpack them all hunting for a cover.
const MAX_GUESSES: usize = 10;

fn sips() -> Command {
    let mut c = Command::new("/usr/bin/sips");
    c.stdin(Stdio::null());
    c
}

/// Width and height as `sips` reads them; `None` if it can't read the file.
fn size(file: &Path) -> Option<(u32, u32)> {
    let out = sips().args(["-g", "pixelWidth", "-g", "pixelHeight"]).arg(file).output().ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    let get = |key: &str| text.lines().find_map(|l| l.trim().strip_prefix(key)?.trim_start_matches(':').trim().parse::<u32>().ok());
    Some((get("pixelWidth")?, get("pixelHeight")?)).filter(|&(w, h)| w > 0 && h > 0)
}

/// Try each candidate in turn and write the first one that works to `dest`.
/// Only the picture being tried is ever unpacked.
pub fn make(epub: &Epub, dest: &Path) -> bool {
    let mut guesses = 0;
    for (n, cover) in epub.covers.iter().enumerate() {
        if cover.fallback {
            guesses += 1;
            if guesses > MAX_GUESSES {
                break;
            }
        }
        let dir = epub.scratch.0.join(format!("picture-{n}"));
        let ok = fs::create_dir_all(&dir).is_ok() && unzip(&epub.zip, &[literal(&cover.path)], &dir) && shrink(&dir.join(&cover.path), dest, cover.fallback);
        let _ = fs::remove_dir_all(&dir);
        if ok {
            return true;
        }
    }
    false
}

fn shrink(file: &Path, dest: &Path, guess: bool) -> bool {
    let Some((w, h)) = size(file) else { return false };
    if guess && w.min(h) < SMALLEST_GUESS {
        return false;
    }
    let mut cmd = sips();
    cmd.args(["-s", "format", "jpeg", "-s", "formatOptions", "80"]);
    // `-Z` also scales up, so only ask for it when the picture is too big.
    if w.max(h) > LONGEST_SIDE {
        cmd.args(["-Z", &LONGEST_SIDE.to_string()]);
    }
    let _ = fs::remove_file(dest);
    let done = cmd.arg(file).arg("--out").arg(dest).output().is_ok_and(|o| o.status.success());
    done && fs::metadata(dest).is_ok_and(|m| m.len() > 0) && size(dest).is_some()
}
