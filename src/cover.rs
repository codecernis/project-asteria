//! Pick a cover picture and shrink it to a small JPEG: with macOS's `sips`, or on Linux with the app itself.

use crate::epub::{Epub, literal};
use std::fs;
use std::io::Read;
use std::path::Path;
use std::process::{Command, Stdio};

const LONGEST_SIDE: u32 = 600;
/// Pictures from page content are only a guess, so they must be big enough to be a cover.
const SMALLEST_GUESS: u32 = 150;
/// A book can have hundreds of pictures; don't unpack them all hunting for a cover.
const MAX_GUESSES: usize = 10;
/// The most a cover may unpack to. The size in the zip's listing can lie, so this is counted as it comes out.
const MOST_COVER_BYTES: u64 = 20 << 20;
/// The most pixels a cover may have. Decoding takes about 4 bytes a pixel, so a huge one would swamp memory.
const MOST_COVER_PIXELS: u64 = 40_000_000;

#[cfg(not(target_os = "linux"))]
fn sips() -> Command {
    let mut c = Command::new("/usr/bin/sips");
    c.stdin(Stdio::null());
    c
}

/// Width and height as `sips` reads them; `None` if it can't read the file.
#[cfg(not(target_os = "linux"))]
fn size(file: &Path) -> Option<(u32, u32)> {
    let out = sips().args(["-g", "pixelWidth", "-g", "pixelHeight"]).arg(file).output().ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    let get = |key: &str| text.lines().find_map(|l| l.trim().strip_prefix(key)?.trim_start_matches(':').trim().parse::<u32>().ok());
    Some((get("pixelWidth")?, get("pixelHeight")?)).filter(|&(w, h)| w > 0 && h > 0)
}

/// Stream one entry out of the zip into `to`, and give up, writing no more, once it passes `MOST_COVER_BYTES`.
fn extract(zip: &Path, entry: &str, to: &Path) -> bool {
    let Ok(mut child) = Command::new("/usr/bin/unzip").args(["-p", "-P", ""]).arg(zip).arg(literal(entry)).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn() else {
        return false;
    };
    let Some(stdout) = child.stdout.take() else { return false };
    let copied = fs::File::create(to).and_then(|mut file| std::io::copy(&mut stdout.take(MOST_COVER_BYTES + 1), &mut file));
    let within = copied.is_ok_and(|n| n > 0 && n <= MOST_COVER_BYTES);
    if !within {
        let _ = child.kill();
    }
    let status = child.wait();
    let done = within && status.is_ok_and(|s| matches!(s.code(), Some(0 | 1)));
    if !done {
        let _ = fs::remove_file(to);
    }
    done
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
        let ext = Path::new(&cover.path).extension().and_then(|e| e.to_str()).filter(|e| e.len() <= 5 && e.chars().all(|c| c.is_ascii_alphanumeric())).unwrap_or("img");
        let file = dir.join(format!("cover.{ext}"));
        let ok = fs::create_dir_all(&dir).is_ok() && extract(&epub.zip, &cover.path, &file) && shrink(&file, dest, cover.fallback);
        let _ = fs::remove_dir_all(&dir);
        if ok {
            return true;
        }
    }
    false
}

/// The app decodes pictures anyway, so it does this too, as a program of its own. It checks the size before unpacking.
#[cfg(target_os = "linux")]
fn shrink(file: &Path, dest: &Path, guess: bool) -> bool {
    let Some(app) = std::env::current_exe().ok().map(|me| me.with_file_name("asteria")) else { return false };
    let _ = fs::remove_file(dest);
    let limits = [u64::from(LONGEST_SIDE), if guess { u64::from(SMALLEST_GUESS) } else { 1 }, MOST_COVER_PIXELS].map(|n| n.to_string());
    let done = Command::new(app).arg("--cover").arg(file).arg(dest).args(limits).stdin(Stdio::null()).output().is_ok_and(|o| o.status.success());
    done && fs::metadata(dest).is_ok_and(|m| m.len() > 0)
}

#[cfg(not(target_os = "linux"))]
fn shrink(file: &Path, dest: &Path, guess: bool) -> bool {
    let Some((w, h)) = size(file) else { return false };
    if u64::from(w) * u64::from(h) > MOST_COVER_PIXELS {
        return false;
    }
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
