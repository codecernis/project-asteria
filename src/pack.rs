//! Write a compiled book to disk as a versioned pack.

use crate::because;
use crate::clean::{self, Chapter};
use crate::epub::Epub;
use crate::html;
use crate::token::{Tag, Token, letters};
use std::fmt::Write as _;
use std::path::{Path, PathBuf};
use std::process;
#[cfg(not(target_os = "linux"))]
use std::process::{Command, Stdio};
use std::{env, fs};

pub const FORMAT_VERSION: u32 = 1;

pub struct Book {
    pub id: String,
    pub title: String,
    pub author: String,
    pub chapters: Vec<(Chapter, Vec<Token>)>,
    pub boilerplate: Vec<String>,
}

fn fnv(s: &str) -> u64 {
    s.bytes().fold(0xcbf2_9ce4_8422_2325, |h, b| (h ^ u64::from(b)).wrapping_mul(0x0100_0000_01b3))
}

/// Hash of a paragraph's letters only, so punctuation fixes don't move readers.
pub fn paragraph_hash(text: &str) -> String {
    let key: String = text.chars().filter(|c| c.is_alphanumeric()).flat_map(char::to_lowercase).collect();
    format!("{:08x}", fnv(&key) as u32)
}

pub fn book_id(title: &str, author: &str) -> String {
    let slug: String = title
        .to_lowercase()
        .chars()
        .filter(|c| !matches!(c, '\'' | '’'))
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '-' })
        .collect();
    let slug = slug.split('-').filter(|p| !p.is_empty()).collect::<Vec<_>>().join("-");
    let slug: String = slug.chars().take(48).collect();
    format!("{}-{:06x}", slug.trim_matches('-'), fnv(&format!("{title}\n{author}")) & 0xff_ffff)
}

pub fn compile(epub: &Epub, keep_notes: bool) -> Result<Book, String> {
    let docs: Vec<Vec<html::Block>> = epub.docs.iter().map(|d| html::blocks(d, keep_notes)).collect();
    let boiler = clean::boilerplate(&docs);
    let mut chapters = Vec::new();
    for doc in &docs {
        let Some(chapter) = clean::chapter(doc, &boiler, keep_notes) else { continue };
        let words: usize = chapter.paras[1..].iter().map(|p| p.text.split_whitespace().count()).sum();
        // Covers, credits and contents pages: short, and before the story starts.
        if chapters.is_empty() && words < 200 && docs.len() > 3 {
            continue;
        }
        let tokens = clean::tokens(&chapter);
        chapters.push((chapter, tokens));
    }
    if chapters.is_empty() {
        return Err("This book has no readable chapters.".into());
    }
    let mut boilerplate: Vec<String> = boiler.into_iter().collect();
    boilerplate.sort();
    Ok(Book {
        id: book_id(&epub.title, &epub.author),
        title: epub.title.clone(),
        author: epub.author.clone(),
        chapters,
        boilerplate,
    })
}

fn quote(out: &mut String, s: &str) {
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            c if (c as u32) < 0x20 => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out.push('"');
}

fn number(x: f64) -> f64 {
    (x * 10_000.0).round() / 10_000.0
}

pub fn chapter_json(chapter: &Chapter, tokens: &[Token]) -> String {
    let mut s = format!("{{\"format_version\":{FORMAT_VERSION},\"title\":");
    quote(&mut s, &chapter.title);
    s.push_str(",\"paragraphs\":[");
    let mut start = 0;
    for (p, para) in chapter.paras.iter().enumerate() {
        while tokens[start].paragraph < p {
            start += 1;
        }
        let _ = write!(s, "{}{{\"start\":{start},\"hash\":\"{}\"}}", if p > 0 { "," } else { "" }, paragraph_hash(&para.text));
    }
    s.push_str("],\"tokens\":[");
    for (i, t) in tokens.iter().enumerate() {
        s.push_str(if i > 0 { ",[" } else { "[" });
        quote(&mut s, &t.text);
        let _ = write!(s, ",\"{}\",{},{},{},{},{}]", t.tag.name(), t.anchor, number(t.weight), t.sentence, t.paragraph, u8::from(t.glue));
    }
    s.push_str("]}");
    s
}

fn book_json(book: &Book, source: &str, source_path: &str, imported_at: u64) -> String {
    let mut s = format!("{{\"format_version\":{FORMAT_VERSION}");
    for (key, value) in [("id", &book.id), ("title", &book.title), ("author", &book.author), ("source", &source.to_string()), ("source_path", &source_path.to_string())] {
        let _ = write!(s, ",\"{key}\":");
        quote(&mut s, value);
    }
    let _ = write!(s, ",\"imported_at\":{imported_at},\"chapters\":[");
    for (i, (c, tokens)) in book.chapters.iter().enumerate() {
        s.push_str(if i > 0 { ",{\"title\":" } else { "{\"title\":" });
        quote(&mut s, &c.title);
        let words = tokens.iter().filter(|t| letters(&t.text) > 0).count();
        let weight: f64 = tokens.iter().map(|t| t.weight).sum();
        let cards = tokens.iter().filter(|t| t.tag == Tag::Card).count();
        let _ = write!(s, ",\"words\":{words},\"weight\":{},\"cards\":{cards}}}", number(weight));
    }
    s.push_str("]}");
    s
}

/// Write to a temp folder beside the target, then swap it in, so a failed
/// import never leaves half a book or damages the old one.
pub fn write(book: &Book, books_dir: &Path, source: &str, source_path: &str, cover: Option<&Path>) -> Result<PathBuf, String> {
    let target = books_dir.join(&book.id);
    let temp = books_dir.join(format!(".{}.{}.new", book.id, process::id()));
    let old = books_dir.join(format!(".{}.{}.old", book.id, process::id()));
    let io = |e: std::io::Error| because("The library folder can't be written to", &e);
    let fill = || -> Result<(), String> {
        fs::create_dir_all(temp.join("chapters")).map_err(io)?;
        for (i, (chapter, tokens)) in book.chapters.iter().enumerate() {
            fs::write(temp.join(format!("chapters/{i:04}.json")), chapter_json(chapter, tokens)).map_err(io)?;
        }
        if let Some(cover) = cover {
            fs::copy(cover, temp.join("cover.jpg")).map_err(io)?;
        }
        let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs());
        fs::write(temp.join("book.json"), book_json(book, source, source_path, now)).map_err(io)
    };
    let swap = || -> Result<(), String> {
        if target.exists() {
            fs::rename(&target, &old).map_err(io)?;
        }
        fs::rename(&temp, &target).map_err(|e| {
            let _ = fs::rename(&old, &target);
            io(e)
        })
    };
    let result = fill().and_then(|()| swap());
    let _ = fs::remove_dir_all(&temp);
    if target.exists() {
        let _ = fs::remove_dir_all(&old);
    }
    result.map(|()| target)
}

/// Not every Linux has a `kill` to run; all have this folder.
#[cfg(target_os = "linux")]
fn alive(pid: &str) -> bool {
    Path::new("/proc").join(pid).exists()
}

#[cfg(not(target_os = "linux"))]
fn alive(pid: &str) -> bool {
    Command::new("/bin/kill").args(["-0", pid]).stderr(Stdio::null()).status().is_ok_and(|s| s.success())
}

fn is_pid(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())
}

/// Clear what imports that died left behind: half-built packs, packs set aside
/// mid-swap and unpacked temp folders. Anything owned by a live process stays.
pub fn tidy(books_dir: &Path) {
    for entry in fs::read_dir(books_dir).into_iter().flatten().flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        let Some((stem, kind)) = name.strip_prefix('.').and_then(|r| r.rsplit_once('.')) else { continue };
        let Some((id, pid)) = stem.rsplit_once('.') else { continue };
        if !matches!(kind, "new" | "old") || !is_pid(pid) || alive(pid) {
            continue;
        }
        // An old pack is the only copy if the swap died before the new one landed.
        if kind == "old" && !books_dir.join(id).exists() {
            let _ = fs::rename(entry.path(), books_dir.join(id));
        } else {
            let _ = fs::remove_dir_all(entry.path());
        }
    }
    for entry in fs::read_dir(env::temp_dir()).into_iter().flatten().flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        let pid = name.strip_prefix("asteria-").and_then(|r| r.split('-').next()).unwrap_or("");
        if is_pid(pid) && !alive(pid) {
            let _ = fs::remove_dir_all(entry.path());
        }
    }
}

/// A chapter as plain text, for checking the cleaner by eye.
pub fn readable(chapter: &Chapter) -> String {
    let mut s = String::new();
    for (i, p) in chapter.paras.iter().enumerate() {
        match p.tag {
            Tag::Title if i == 0 => {
                let _ = writeln!(s, "# {}\n", p.text);
            }
            Tag::Title => {
                let _ = writeln!(s, "## {}\n", p.text);
            }
            Tag::Pause => s.push_str("* * *\n\n"),
            Tag::Card => {
                s.push_str("┌─ card\n");
                for line in p.text.lines() {
                    let _ = writeln!(s, "│ {line}");
                }
                s.push_str("└─\n\n");
            }
            Tag::System | Tag::Message => {
                let _ = writeln!(s, "({}) {}\n", p.tag.name(), p.text);
            }
            Tag::Normal => {
                let _ = writeln!(s, "{}\n", p.text);
            }
        }
    }
    s
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ids_are_stable_readable_and_distinct() {
        let a = book_id("Omniscient Reader's Viewpoint", "Sing Shong");
        assert!(a.starts_with("omniscient-readers-viewpoint-"), "{a}");
        assert_eq!(a, book_id("Omniscient Reader's Viewpoint", "Sing Shong"));
        assert_ne!(a, book_id("Omniscient Reader's Viewpoint", "Other"));
        assert!(!book_id("诡秘之主", "x").is_empty());
    }

    #[test]
    fn hash_ignores_punctuation_and_case() {
        assert_eq!(paragraph_hash("“Hello, World!”"), paragraph_hash("hello world"));
        assert_ne!(paragraph_hash("hello"), paragraph_hash("help"));
    }

    #[test]
    fn json_is_escaped() {
        let mut s = String::new();
        quote(&mut s, "a\"b\\c\nd\u{1}");
        assert_eq!(s, r#""a\"b\\c\nd\u0001""#);
    }
}
