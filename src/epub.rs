//! Open an EPUB with macOS's own `unzip` and read its chapters in order.

use crate::because;
use crate::html::{Event, attr, decode, events};
use std::collections::HashMap;
use std::path::{Component, Path, PathBuf};
use std::io::Read;
use std::process::{Command, Stdio};
use std::time::Duration;
use std::{env, fs, process, thread};

pub struct Epub {
    pub title: String,
    pub author: String,
    /// Chapter markup, in reading order.
    pub docs: Vec<String>,
    /// A plainly named link to the EPUB, and where to find a cover in it, best guess first.
    pub zip: PathBuf,
    pub covers: Vec<Cover>,
    /// Holds the unpacked text, and later any picture tried; deleted with the book.
    pub scratch: Scratch,
}

pub struct Cover {
    /// Path inside the zip.
    pub path: String,
    /// Only a guess from the page content, so it must look like a cover.
    pub fallback: bool,
}

/// A temp folder that cleans up after itself.
pub struct Scratch(pub PathBuf);

impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

pub const NOT_EPUB: &str = "This isn't an EPUB.";
pub const DAMAGED: &str = "This file is damaged.";
const DRM: &str = "This book is copy-protected (DRM), so it can't be imported.";

/// The most text a book may unpack to. Compiling takes about 25 times as much memory, and the longest real book so far
/// is a tenth of this.
const MOST_TEXT: u64 = 200 << 20;
/// Every Mac has it. Most Linux systems do.
const NO_UNZIP: &str = "Asteria needs a small program called unzip. Install it, then import again.";
const TOO_BIG: &str = "This book is too big to import.";
/// How often to measure a book while it unpacks.
const LOOK_EVERY: Duration = Duration::from_millis(10);

/// `unzip`, told on Linux that names are UTF-8: in a plain `C` locale it would write `第1章` as `#U7b2c1#U7ae0`.
pub fn unzip_command() -> Command {
    let mut command = Command::new("/usr/bin/unzip");
    if cfg!(target_os = "linux") {
        command.env("LC_ALL", "C.UTF-8");
    }
    command
}

/// Unzip some entries. Never prompts: stdin is closed and the password is empty.
/// Exit 1 is a warning and 11 is "pattern matched nothing"; both are fine,
/// but after a warning a file may be empty. Refused too if a link came out: it could show a file from outside the book.
/// The size in the zip's listing can lie, so what comes out is measured on the way, and `unzip` is stopped past `MOST_TEXT`.
fn unzip(zip: &Path, patterns: &[String], into: &Path) -> Result<(), &'static str> {
    let mut child = unzip_command()
        .args(["-qq", "-o", "-P", ""])
        .arg(zip)
        .args(patterns)
        .arg("-d")
        .arg(into)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| if cfg!(target_os = "linux") && e.kind() == std::io::ErrorKind::NotFound { NO_UNZIP } else { DAMAGED })?;
    let status = loop {
        match child.try_wait() {
            Ok(Some(status)) => break status,
            Ok(None) if size(into).is_none_or(|n| n <= MOST_TEXT) => thread::sleep(LOOK_EVERY),
            stopped => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(if stopped.is_ok() { TOO_BIG } else { DAMAGED });
            }
        }
    };
    if !matches!(status.code(), Some(0 | 1 | 11)) {
        return Err(DAMAGED);
    }
    match size(into) {
        Some(n) if n <= MOST_TEXT => Ok(()),
        Some(_) => Err(TOO_BIG),
        None => Err(DAMAGED),
    }
}

/// Bytes in the files of a folder; `None` if there is a link anywhere in it.
fn size(dir: &Path) -> Option<u64> {
    let mut total = 0;
    for entry in fs::read_dir(dir).into_iter().flatten().flatten() {
        // Not followed, if it's a link.
        let meta = entry.metadata().ok()?;
        if meta.is_symlink() {
            return None;
        }
        total += if meta.is_dir() { size(&entry.path())? } else { meta.len() };
    }
    Some(total)
}

/// What the zip says some entries unpack to, from the last line of its listing: `3 files, 357 bytes uncompressed, …`.
fn claimed_size(zip: &Path, patterns: &[String]) -> Option<u64> {
    let out = unzip_command().args(["-Z", "-t"]).arg(zip).args(patterns).stdin(Stdio::null()).output().ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    text.lines().rev().find_map(|l| l.split_once(", ")?.1.split_once(" bytes uncompressed")?.0.parse().ok())
}

/// A file's text: UTF-8, or UTF-16 with a mark or a plain `<` at the start to show it.
fn text(bytes: &[u8]) -> String {
    let wide = |unit: fn([u8; 2]) -> u16, from: usize| String::from_utf16_lossy(&bytes[from..].as_chunks::<2>().0.iter().map(|&b| unit(b)).collect::<Vec<_>>());
    match bytes {
        [0xff, 0xfe, ..] => wide(u16::from_le_bytes, 2),
        [0xfe, 0xff, ..] => wide(u16::from_be_bytes, 2),
        [b'<', 0, ..] => wide(u16::from_le_bytes, 0),
        [0, b'<', ..] => wide(u16::from_be_bytes, 0),
        _ => String::from_utf8_lossy(bytes.strip_prefix(b"\xef\xbb\xbf").unwrap_or(bytes)).into_owned(),
    }
}

/// Backslash the characters unzip treats as wildcards.
pub fn literal(name: &str) -> String {
    name.chars().flat_map(|c| if "*?[]\\".contains(c) { vec!['\\', c] } else { vec![c] }).collect()
}

pub fn read(path: &Path) -> Result<Epub, String> {
    let len = fs::metadata(path).ok().filter(|m| m.is_file()).ok_or("This file can't be found.")?.len();
    if len == 0 {
        return Err("This file is empty.".into());
    }
    let mut magic = [0u8; 2];
    let mut file = fs::File::open(path).map_err(|e| because("This file can't be opened", &e))?;
    if file.read_exact(&mut magic).is_err() || &magic != b"PK" {
        return Err(NOT_EPUB.into());
    }
    let stamp = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_nanos());
    let dir = Scratch(env::temp_dir().join(format!("asteria-{}-{stamp}", process::id())));
    fs::create_dir_all(&dir.0).map_err(|e| because("The temporary folder can't be written to", &e))?;
    // unzip reads `[1]` in the zip's own path as a pattern and may open a neighbour, so it gets a link with a plain name.
    // The link sits outside the folder being unpacked into, so no entry can write through it.
    let (zip, text_dir) = (dir.0.join("book.epub"), dir.0.join("text"));
    let real = fs::canonicalize(path).map_err(|_| "This file can't be found.")?;
    fs::create_dir(&text_dir).and_then(|_| std::os::unix::fs::symlink(real, &zip)).map_err(|e| because("The temporary folder can't be written to", &e))?;
    // Text only: Lord of Mysteries is 66 MB, nearly all of it pictures.
    let pages = ["*.xhtml", "*.html", "*.htm", "*.opf", "*.xml"].map(String::from);
    if claimed_size(&zip, &pages).is_some_and(|n| n > MOST_TEXT) {
        return Err(TOO_BIG.into());
    }
    unzip(&zip, &pages, &text_dir)?;
    let container = fs::read(text_dir.join("META-INF/container.xml")).map(|b| text(&b)).map_err(|_| NOT_EPUB)?;
    if text_dir.join("META-INF/rights.xml").exists() || text_dir.join("META-INF/sinf.xml").exists() || encrypted(&text_dir) {
        return Err(DRM.into());
    }
    let opf = events(&container)
        .iter()
        .find_map(|e| match e {
            Event::Open { name, attrs, .. } if name == "rootfile" => attr(attrs, "full-path"),
            _ => None,
        })
        .ok_or(NOT_EPUB)?;
    let opf_path = inside(&text_dir, &text_dir, &opf).ok_or(DAMAGED)?;
    let package = fs::read(&opf_path).map(|b| text(&b)).map_err(|_| DAMAGED)?;

    let (mut title, mut author) = (String::new(), String::new());
    let mut items: HashMap<String, String> = HashMap::new();
    let mut spine: Vec<String> = Vec::new();
    let mut field: Option<String> = None;
    let (mut by_property, mut by_meta, mut by_guide) = (None, None, None);
    for event in events(&package) {
        match event {
            Event::Open { name, attrs, closed } => match name.as_str() {
                "item" => {
                    if let (Some(id), Some(href)) = (attr(attrs, "id"), attr(attrs, "href")) {
                        if attr(attrs, "properties").is_some_and(|p| p.split_whitespace().any(|t| t == "cover-image")) {
                            by_property = Some(href.clone());
                        }
                        items.insert(id, href);
                    }
                }
                "itemref" => spine.extend(attr(attrs, "idref")),
                "meta" if attr(attrs, "name").as_deref() == Some("cover") => by_meta = attr(attrs, "content"),
                "reference" if attr(attrs, "type").as_deref() == Some("cover") => by_guide = attr(attrs, "href"),
                "dc:title" | "dc:creator" if !closed => field = Some(name),
                _ => {}
            },
            Event::Close(_) => field = None,
            Event::Text(_) | Event::Literal(_) => {
                let slot = match field.as_deref() {
                    Some("dc:title") => &mut title,
                    Some("dc:creator") => &mut author,
                    _ => continue,
                };
                if slot.is_empty() {
                    *slot = match event {
                        Event::Text(t) => decode(t).trim().to_string(),
                        Event::Literal(t) => t.trim().to_string(),
                        _ => unreachable!(),
                    };
                }
            }
        }
    }
    if title.is_empty() {
        title = path.file_stem().unwrap_or_default().to_string_lossy().into_owned();
    }
    // Where things are inside the zip, for finding pictures later.
    let zip_opf = inside(Path::new(""), Path::new(""), &opf).ok_or(DAMAGED)?;
    let zip_base = zip_opf.parent().unwrap_or(Path::new("")).to_path_buf();
    let base = opf_path.parent().unwrap_or(&text_dir).to_path_buf();
    let mut docs = Vec::with_capacity(spine.len());
    let mut fallbacks = Vec::new();
    for id in &spine {
        let href = items.get(id).ok_or(DAMAGED)?;
        let href = percent_decode(href.split('#').next().unwrap_or(""));
        let file = inside(&text_dir, &base, &href).ok_or(DAMAGED)?;
        let bytes = fs::read(&file).map_err(|_| DAMAGED)?;
        if bytes.is_empty() {
            return Err(DAMAGED.into()); // `unzip` couldn't unpack it, and only warned
        }
        let markup = text(&bytes);
        if let Some(page) = inside(Path::new(""), &zip_base, &href) {
            fallbacks.extend(images(&markup, page.parent().unwrap_or(Path::new(""))));
        }
        docs.push(markup);
    }

    let mut covers: Vec<Cover> = Vec::new();
    for href in [by_property, by_meta.and_then(|id| items.get(&id).cloned()), by_guide].into_iter().flatten() {
        let href = percent_decode(href.split('#').next().unwrap_or(""));
        let Some(target) = inside(Path::new(""), &zip_base, &href) else { continue };
        let is_page = matches!(target.extension().and_then(|e| e.to_str()), Some("xhtml" | "html" | "htm"));
        let found = if is_page {
            let page = fs::read(text_dir.join(&target)).map(|b| text(&b)).unwrap_or_default();
            images(&page, target.parent().unwrap_or(Path::new(""))).into_iter().next()
        } else {
            Some(target.to_string_lossy().into_owned())
        };
        covers.extend(found.map(|path| Cover { path, fallback: false }));
    }
    covers.extend(fallbacks.into_iter().map(|path| Cover { path, fallback: true }));
    let mut seen = std::collections::HashSet::new();
    covers.retain(|c| seen.insert(c.path.clone()));
    Ok(Epub { title, author, docs, zip, covers, scratch: dir })
}

/// Pictures a page shows, in order, as zip paths. `<img>` and SVG `<image>`.
fn images(markup: &str, page_dir: &Path) -> Vec<String> {
    let mut out = Vec::new();
    for event in events(markup) {
        let Event::Open { name, attrs, .. } = event else { continue };
        let src = match name.as_str() {
            "img" => attr(attrs, "src"),
            "image" => attr(attrs, "xlink:href").or_else(|| attr(attrs, "href")),
            _ => None,
        };
        let Some(src) = src.map(|s| percent_decode(s.split('#').next().unwrap_or(""))) else { continue };
        if src.contains(':') {
            continue; // data: and web addresses
        }
        out.extend(inside(Path::new(""), page_dir, &src).map(|p| p.to_string_lossy().into_owned()));
    }
    out
}

/// True when `encryption.xml` locks anything but fonts. Font obfuscation is not DRM.
fn encrypted(root: &Path) -> bool {
    let Ok(xml) = fs::read(root.join("META-INF/encryption.xml")).map(|b| text(&b)) else { return false };
    let mut method = String::new();
    for event in events(&xml) {
        let Event::Open { name, attrs, .. } = event else { continue };
        match name.as_str() {
            "encryptionmethod" => method = attr(attrs, "Algorithm").unwrap_or_default(),
            "cipherreference" => {
                let uri = attr(attrs, "URI").unwrap_or_default().to_lowercase();
                let font = ["ttf", "otf", "ttc", "woff", "woff2", "eot"].iter().any(|e| uri.ends_with(&format!(".{e}")));
                let obfuscated = method == "http://www.idpf.org/2008/embedding" || method == "http://ns.adobe.com/pdf/enc#RC";
                if !font && !obfuscated {
                    return true;
                }
            }
            _ => {}
        }
    }
    false
}

/// Join `rel` to `base`, refusing absolute paths. `base` is `root` or a folder under it, and `..` is resolved by name.
/// `None` if the result would climb above `root`.
fn inside(root: &Path, base: &Path, rel: &str) -> Option<PathBuf> {
    let mut out = base.to_path_buf();
    if !out.starts_with(root) {
        return None;
    }
    for part in Path::new(rel).components() {
        match part {
            Component::Normal(p) => out.push(p),
            Component::CurDir => {}
            Component::ParentDir if out != root && out.pop() => {}
            _ => return None,
        }
    }
    Some(out)
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        let hex = (bytes[i] == b'%').then(|| bytes.get(i + 1..i + 3)).flatten();
        match hex.and_then(|h| std::str::from_utf8(h).ok()).and_then(|h| u8::from_str_radix(h, 16).ok()) {
            Some(b) => {
                out.push(b);
                i += 3;
            }
            None => {
                out.push(bytes[i]);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hrefs_are_decoded_and_resolved() {
        assert_eq!(percent_decode("a%20b%C3%A9.xhtml"), "a bé.xhtml");
        assert_eq!(percent_decode("100%"), "100%");
        let (root, ops) = (Path::new("/t"), Path::new("/t/OPS"));
        assert_eq!(inside(root, ops, "../text/a.html"), Some(PathBuf::from("/t/text/a.html")));
        assert_eq!(inside(root, root, "/etc/passwd"), None);
        assert_eq!(inside(root, ops, "../../etc/passwd"), None);
        assert_eq!(inside(Path::new(""), Path::new("OPS"), "../../x"), None);
        assert_eq!(inside(Path::new(""), Path::new("OPS"), "../x"), Some(PathBuf::from("x")));
    }

    #[test]
    fn unzip_patterns_are_literal() {
        assert_eq!(literal("a [1]*?\\b.jpg"), "a \\[1\\]\\*\\?\\\\b.jpg");
    }

    #[test]
    fn pictures_are_found_in_img_and_svg_image() {
        let page = r#"<p><img src="../i/a%20b.jpg"/><svg><image xlink:href="c.png"/></svg><img src="https://x/y.png"/></p>"#;
        assert_eq!(images(page, Path::new("OPS/text")), ["OPS/i/a b.jpg", "OPS/text/c.png"]);
    }
}
