//! Open an EPUB with macOS's own `unzip` and read its chapters in order.

use crate::html::{Event, attr, decode, events};
use std::collections::HashMap;
use std::path::{Component, Path, PathBuf};
use std::process::Command;
use std::{env, fs, process};

pub struct Epub {
    pub title: String,
    pub author: String,
    /// Chapter markup, in reading order.
    pub docs: Vec<String>,
}

/// A temp folder that cleans up after itself.
struct Scratch(PathBuf);

impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

pub fn read(path: &Path) -> Result<Epub, String> {
    let shown = path.display();
    if !path.is_file() {
        return Err(format!("{shown}: no such file"));
    }
    let stamp = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_nanos());
    let dir = Scratch(env::temp_dir().join(format!("speed-reader-{}-{stamp}", process::id())));
    fs::create_dir_all(&dir.0).map_err(|e| format!("{}: {e}", dir.0.display()))?;
    // Text only: Lord of Mysteries is 66 MB, nearly all of it pictures.
    // unzip exits 11 when one of these patterns matches nothing, which is fine.
    let out = Command::new("/usr/bin/unzip")
        .args(["-qq", "-o"])
        .arg(path)
        .args(["*.xhtml", "*.html", "*.htm", "*.opf", "*.xml", "-d"])
        .arg(&dir.0)
        .output()
        .map_err(|e| format!("could not run unzip: {e}"))?;
    let container = fs::read_to_string(dir.0.join("META-INF/container.xml")).map_err(|_| {
        let why = String::from_utf8_lossy(&out.stderr);
        format!("{shown}: not a readable EPUB{}", why.lines().next().map_or(String::new(), |l| format!(" ({})", l.trim())))
    })?;
    let opf = events(&container)
        .iter()
        .find_map(|e| match e {
            Event::Open { name, attrs, .. } if name == "rootfile" => attr(attrs, "full-path"),
            _ => None,
        })
        .ok_or(format!("{shown}: no package file listed"))?;
    let opf_path = inside(&dir.0, &opf).ok_or(format!("{shown}: bad package path"))?;
    let package = fs::read_to_string(&opf_path).map_err(|e| format!("{shown}: {opf}: {e}"))?;

    let (mut title, mut author) = (String::new(), String::new());
    let mut items: HashMap<String, String> = HashMap::new();
    let mut spine: Vec<String> = Vec::new();
    let mut field: Option<String> = None;
    for event in events(&package) {
        match event {
            Event::Open { name, attrs, closed } => match name.as_str() {
                "item" => {
                    if let (Some(id), Some(href)) = (attr(attrs, "id"), attr(attrs, "href")) {
                        items.insert(id, href);
                    }
                }
                "itemref" => spine.extend(attr(attrs, "idref")),
                "dc:title" | "dc:creator" if !closed => field = Some(name),
                _ => {}
            },
            Event::Close(_) => field = None,
            Event::Text(t) => {
                let slot = match field.as_deref() {
                    Some("dc:title") => &mut title,
                    Some("dc:creator") => &mut author,
                    _ => continue,
                };
                if slot.is_empty() {
                    *slot = decode(t).trim().to_string();
                }
            }
        }
    }
    if title.is_empty() {
        title = path.file_stem().unwrap_or_default().to_string_lossy().into_owned();
    }
    let base = opf_path.parent().unwrap_or(&dir.0).to_path_buf();
    let mut docs = Vec::with_capacity(spine.len());
    for id in &spine {
        let href = items.get(id).ok_or(format!("{shown}: spine lists unknown item {id}"))?;
        let href = percent_decode(href.split('#').next().unwrap_or(""));
        let file = inside(&base, &href).ok_or(format!("{shown}: bad chapter path {href}"))?;
        let bytes = fs::read(&file).map_err(|e| format!("{shown}: {href}: {e}"))?;
        docs.push(String::from_utf8_lossy(&bytes).into_owned());
    }
    Ok(Epub { title, author, docs })
}

/// Join `rel` to `base`, refusing absolute paths. `..` is resolved by name.
fn inside(base: &Path, rel: &str) -> Option<PathBuf> {
    let mut out = base.to_path_buf();
    for part in Path::new(rel).components() {
        match part {
            Component::Normal(p) => out.push(p),
            Component::CurDir => {}
            Component::ParentDir if out.pop() => {}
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
        assert_eq!(inside(Path::new("/t/OPS"), "../text/a.html"), Some(PathBuf::from("/t/text/a.html")));
        assert_eq!(inside(Path::new("/t"), "/etc/passwd"), None);
    }
}
