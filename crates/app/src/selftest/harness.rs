//! What every self-test needs: checks that print, real keys and clicks, and books made on the spot.

use std::cell::Cell;
use std::path::{Path, PathBuf};
use std::rc::Rc;

use asteria_core::Token;
use slint::winit_030::WinitWindowAccessor;
use slint::{ComponentHandle, Model as _};

use super::{wait, until};
use crate::app::App;
use crate::platform::{self, Control, Held, Mouse};
use crate::ui::{Main, Question, Reading};

/// Mac key codes and what they type.
pub type K = (u16, &'static str);
pub const SPACE: K = (49, " ");
pub const LEFT: K = (123, "\u{F702}");
pub const RIGHT: K = (124, "\u{F703}");
pub const DOWN: K = (125, "\u{F701}");
pub const UP: K = (126, "\u{F700}");
pub const H: K = (4, "h");
pub const J: K = (38, "j");
pub const KK: K = (40, "k");
pub const L: K = (37, "l");
pub const BEFORE: K = (33, "[");
pub const AFTER: K = (30, "]");
pub const T_KEY: K = (17, "t");
pub const M: K = (46, "m");
pub const B: K = (11, "b");
pub const RETURN: K = (36, "\r");
pub const ESC: K = (53, "\u{1b}");

/// A test's checks so far.
pub struct T {
    pub app: Rc<App>,
    ok: Cell<bool>,
}

impl T {
    pub fn new(app: &Rc<App>) -> T {
        T { app: app.clone(), ok: Cell::new(true) }
    }

    pub fn check(&self, what: impl AsRef<str>, passed: bool) -> bool {
        println!("  {} {}", if passed { "ok  " } else { "FAIL" }, what.as_ref());
        self.ok.set(self.ok.get() && passed);
        passed
    }

    pub fn ok(&self) -> bool {
        self.ok.get()
    }

    /// Down and up, quicker than a hold.
    pub async fn key(&self, key: K) {
        self.key_with(key, Held::default()).await;
    }

    pub async fn key_with(&self, key: K, held: Held) {
        self.send(true, key, held);
        wait(0.03).await;
        self.send(false, key, held);
        wait(0.05).await;
    }

    /// ⌘ and a key, as a menu hears it.
    pub async fn command(&self, key: K) {
        self.key_with(key, Held { command: true, ..Held::default() }).await;
        wait(0.1).await;
    }

    pub fn down(&self, key: K) {
        self.send(true, key, Held::default());
    }

    pub fn up(&self, key: K) {
        self.send(false, key, Held::default());
    }

    /// The system's own repeat of a key that's still down.
    pub fn repeat(&self, key: K) {
        self.send(true, key, Held { repeat: true, ..Held::default() });
    }

    pub fn send(&self, down: bool, key: K, held: Held) {
        self.app.ui.window().with_winit_window(|window| platform::post_key_with(window, down, key.0, key.1, held));
    }

    pub fn mouse(&self, what: Mouse, x: f64, y: f64) {
        self.app.ui.window().with_winit_window(|window| platform::post_mouse(window, what, x, y));
    }

    pub async fn click(&self, x: f64, y: f64) {
        click(self.app.ui.window(), x, y).await;
    }

    /// A click on whatever is called that. False if nothing is.
    pub async fn press(&self, label: &str) -> bool {
        press_in(self.app.ui.window(), label).await
    }

    /// The window's size in points.
    pub fn size(&self) -> (f64, f64) {
        let window = self.app.ui.window();
        let size = window.size().to_logical(window.scale_factor());
        (f64::from(size.width), f64::from(size.height))
    }

    pub fn reading(&self) -> Reading<'_> {
        self.app.ui.global::<Reading>()
    }

    pub fn asking(&self) -> bool {
        self.app.ui.global::<Question>().get_shown()
    }

    pub fn asks(&self) -> String {
        self.app.ui.global::<Question>().get_asks().into()
    }

    pub fn problem(&self) -> String {
        self.app.ui.global::<Main>().get_problem().into()
    }

    /// The chapter and word the open book is at.
    pub fn at(&self) -> (usize, usize) {
        self.app.model.borrow().reader.as_ref().map_or((usize::MAX, usize::MAX), |r| (r.chapter_index(), r.index()))
    }

    pub fn word(&self) -> String {
        self.app.model.borrow().reader.as_ref().map_or_else(String::new, |r| r.token().text.clone())
    }

    pub fn token(&self) -> Token {
        self.app.model.borrow().reader.as_ref().map_or_else(Token::default, |r| r.token().clone())
    }

    pub fn open(&self) -> bool {
        self.app.model.borrow().reader.is_some()
    }

    pub fn playing(&self) -> bool {
        self.app.model.borrow().playing()
    }

    pub fn wpm(&self) -> i64 {
        self.app.model.borrow().reader.as_ref().map_or(0, |r| r.wpm())
    }

    pub fn text_scale(&self) -> f64 {
        self.app.model.borrow().settings().text_scale
    }

    pub fn books(&self) -> Vec<String> {
        self.app.model.borrow().books.iter().map(|b| b.id.clone()).collect()
    }

    pub async fn playing_within(&self, seconds: f64, want: bool) -> bool {
        until(seconds, || self.playing() == want).await
    }

    /// Opens a book the quick way, not by the keys under test.
    pub async fn open_id(&self, id: &str) {
        let book = self.app.model.borrow().books.iter().find(|b| b.id == id).cloned();
        match book {
            Some(book) => self.app.model.borrow_mut().open(book),
            None => println!("  no book {id}"),
        }
        self.app.refresh();
        wait(0.6).await;
    }

    pub fn close(&self) {
        if self.open() {
            self.app.model.borrow_mut().close();
            self.app.refresh();
        }
    }

    /// Edits the open reader and shows it.
    pub fn reader(&self, edit: impl FnOnce(&mut asteria_core::Reader)) {
        if let Some(reader) = &mut self.app.model.borrow_mut().reader {
            edit(reader);
        }
        self.app.refresh();
    }

    pub fn jump(&self, chapter: usize, word: usize) {
        self.reader(|r| {
            r.go_to_chapter(chapter);
            r.jump(word as isize);
        });
    }

    pub fn home(&self) -> PathBuf {
        self.app.model.borrow().library.root().to_path_buf()
    }

    /// Lists the library again, after books are made or moved.
    pub fn reload(&self) {
        self.app.model.borrow_mut().reload();
        self.app.refresh();
    }

    /// Rows of what's being imported.
    pub fn jobs(&self) -> Vec<crate::importer::Job> {
        self.app.importer.borrow().jobs.clone()
    }

    pub fn shelf_cells(&self) -> usize {
        self.app.ui.global::<crate::ui::Shelf>().get_cells().row_count()
    }
}

pub fn controls(window: &slint::Window) -> Vec<Control> {
    window.with_winit_window(platform::controls).unwrap_or_default()
}

pub async fn click(window: &slint::Window, x: f64, y: f64) {
    window.with_winit_window(|w| platform::post_mouse(w, Mouse::Down, x, y));
    wait(0.04).await;
    window.with_winit_window(|w| platform::post_mouse(w, Mouse::Up, x, y));
    wait(0.12).await;
}

/// The screen reader's tree is built when first asked for, so ask a few times.
pub async fn find(window: &slint::Window, label: &str) -> Option<Control> {
    for _ in 0..20 {
        // A row's words and its switch carry the same name, and only the switch takes a click.
        let mut found: Vec<Control> = controls(window).into_iter().filter(|c| c.label == label || c.value == label).collect();
        found.sort_by_key(|c| c.role == "AXStaticText");
        if let Some(first) = found.into_iter().next() {
            return Some(first);
        }
        wait(0.05).await;
    }
    None
}

pub async fn press_in(window: &slint::Window, label: &str) -> bool {
    let Some(found) = find(window, label).await else { return false };
    click(window, found.x, found.y).await;
    true
}

// Made-up books

/// A word of a made-up chapter.
#[derive(Clone)]
pub struct W(pub String, pub &'static str, pub f64);

pub fn words(text: &str) -> Vec<W> {
    text.split_whitespace().map(|w| W(w.into(), "normal", 1.0)).collect()
}

/// A status window as one token.
pub fn card(text: &str, weight: f64) -> Vec<W> {
    vec![W(text.into(), "card", weight)]
}

/// Numbered words in paragraphs of `per`, a full stop's sentence every `sentence` words.
pub fn plain(tag: &str, paragraphs: usize, per: usize) -> Vec<Vec<W>> {
    (0..paragraphs).map(|p| (0..per).map(|i| W(format!("{tag}{p}x{i}"), "normal", 1.0)).collect()).collect()
}

fn quote(text: &str) -> String {
    format!("\"{}\"", text.replace('\\', "\\\\").replace('"', "\\\"").replace('\n', "\\n"))
}

/// Writes a pack as the importer would. `sentence` is how many words a sentence has.
pub fn pack(books: &Path, id: &str, title: &str, chapters: &[(&str, Vec<Vec<W>>)], sentence: usize) {
    let folder = books.join(id);
    std::fs::create_dir_all(folder.join("chapters")).unwrap();
    let mut about = Vec::new();
    for (c, (name, paragraphs)) in chapters.iter().enumerate() {
        let (mut tokens, mut starts, mut s, mut n, mut weight) = (Vec::new(), Vec::new(), 0usize, 0usize, 0.0);
        for (p, paragraph) in paragraphs.iter().enumerate() {
            starts.push(format!(r#"{{"start":{},"hash":"{id}-{c}-{p}"}}"#, tokens.len()));
            for W(text, tag, w) in paragraph {
                if n == sentence {
                    (s, n) = (s + 1, 0);
                }
                let anchor = usize::from(text.chars().count() > 1);
                tokens.push(format!(r#"[{},"{tag}",{anchor},{w},{s},{p},0]"#, quote(text)));
                weight += w;
                n += 1;
            }
            (s, n) = (s + 1, 0);
        }
        let last = paragraphs.len() - 1;
        tokens.push(format!(r#"["","pause",0,2,{s},{last},0]"#));
        weight += 2.0;
        let words: usize = paragraphs.iter().map(Vec::len).sum();
        about.push(format!(r#"{{"title":{},"words":{words},"weight":{weight}}}"#, quote(name)));
        let chapter = format!(r#"{{"format_version":1,"title":{},"paragraphs":[{}],"tokens":[{}]}}"#, quote(name), starts.join(","), tokens.join(","));
        std::fs::write(folder.join("chapters").join(format!("{c:04}.json")), chapter).unwrap();
    }
    let book = format!(r#"{{"format_version":1,"id":"{id}","title":{},"author":"A","chapters":[{}]}}"#, quote(title), about.join(","));
    std::fs::write(folder.join("book.json"), book).unwrap();
}

/// Books named "Selftest …", with chapters "Chapter 1" and so on, each `paragraphs` of `per` words.
pub fn shelve(t: &T, books: &[(&str, usize)], paragraphs: usize, per: usize) {
    let folder = t.app.model.borrow().library.books_folder().to_path_buf();
    for &(id, count) in books {
        let names: Vec<String> = (1..=count).map(|c| format!("Chapter {c}")).collect();
        let chapters: Vec<(&str, Vec<Vec<W>>)> = names.iter().enumerate().map(|(c, n)| (n.as_str(), plain(&format!("{id}{c}w"), paragraphs, per))).collect();
        pack(&folder, id, &format!("Selftest {id}"), &chapters, 5);
    }
    t.reload();
}

/// A small EPUB of made-up lines, zipped by the system's own `zip`. The same title is the same book.
pub fn epub(folder: &Path, name: &str, title: &str, chapters: usize, lines: usize, prologue: bool) -> PathBuf {
    let file = folder.join(format!("{name}.epub"));
    let inside = folder.join(format!("{name}.unzipped"));
    let _ = std::fs::remove_dir_all(&inside);
    let _ = std::fs::remove_file(&file);
    std::fs::create_dir_all(inside.join("META-INF")).unwrap();
    let write = |name: &str, text: String| std::fs::write(inside.join(name), text).unwrap();
    write("mimetype", "application/epub+zip".into());
    write("META-INF/container.xml", r#"<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#.into());
    let mut parts: Vec<String> = (1..=chapters).map(|c| format!("Part {c}")).collect();
    if prologue {
        parts.insert(0, "Prologue".into());
    }
    let items: String = (0..parts.len()).map(|c| format!(r#"<item id="c{c}" href="c{c}.xhtml" media-type="application/xhtml+xml"/>"#)).collect();
    let spine: String = (0..parts.len()).map(|c| format!(r#"<itemref idref="c{c}"/>"#)).collect();
    write("book.opf", format!(r#"<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">{title}</dc:identifier><dc:title>{title}</dc:title><dc:creator>A Writer</dc:creator><dc:language>en</dc:language></metadata><manifest>{items}</manifest><spine>{spine}</spine></package>"#));
    for (c, part) in parts.iter().enumerate() {
        let text: String = (0..lines).map(|p| format!("<p>Line {p} of {part} walks slowly along the old road.</p>")).collect();
        write(&format!("c{c}.xhtml"), format!(r#"<html xmlns="http://www.w3.org/1999/xhtml"><head><title>{part}</title></head><body><h1>{part}</h1>{text}</body></html>"#));
    }
    let done = std::process::Command::new("zip").args(["-q", "-r"]).arg(std::path::absolute(&file).unwrap()).arg(".").current_dir(&inside).status().unwrap();
    assert!(done.success(), "zip failed");
    std::fs::remove_dir_all(&inside).unwrap();
    file
}

/// A folder of its own inside the test's home, for EPUBs and watched folders.
pub fn scratch(t: &T, name: &str) -> PathBuf {
    let folder = t.home().join("scratch").join(name);
    std::fs::create_dir_all(&folder).unwrap();
    folder
}

/// Every import has ended or is waiting for an answer.
pub async fn settled(t: &T) -> bool {
    use crate::importer::State;
    until(30.0, || !t.app.importer.borrow().busy() && !t.jobs().iter().any(|j| matches!(j.state, State::Waiting | State::Working(_)))).await
}

/// Whether this process holds the system's "keep the display on" claim, as `pmset` sees it.
pub fn keeps_screen_on() -> bool {
    let said = std::process::Command::new("pmset").args(["-g", "assertions"]).output().map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default();
    let mine = format!("pid {}(", std::process::id());
    said.lines().any(|l| l.contains(&mine) && l.contains("PreventUserIdleDisplaySleep"))
}

/// The window comes forward, for the tests that need it to have the focus.
pub async fn front(window: &slint::Window) {
    window.with_winit_window(|w| w.focus_window());
    wait(0.4).await;
}

/// A picture of the window, as rows of pixels.
pub fn shot(window: &slint::Window) -> Option<slint::SharedPixelBuffer<slint::Rgba8Pixel>> {
    window.take_snapshot().ok()
}

pub fn pixel(shot: &slint::SharedPixelBuffer<slint::Rgba8Pixel>, x: f64, y: f64, density: f64) -> (u8, u8, u8) {
    let (x, y) = ((x * density) as usize, (y * density) as usize);
    let p = shot.as_slice()[y.min(shot.height() as usize - 1) * shot.width() as usize + x.min(shot.width() as usize - 1)];
    (p.r, p.g, p.b)
}

pub fn near(a: (u8, u8, u8), hex: u32, by: i32) -> bool {
    [(a.0, 16), (a.1, 8), (a.2, 0)].iter().all(|&(v, s)| (i32::from(v) - (hex >> s & 0xFF) as i32).abs() <= by)
}
