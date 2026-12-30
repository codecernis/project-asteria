#![allow(dead_code)]
//! Made-up chapters and books, as `player/Tests/PlayerCoreTests/ReaderTests.swift` makes them.

use asteria_core::{BookInfo, Chapter, ChapterInfo, Paragraph, Position, Reader, Tag, Token};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::atomic::{AtomicU32, Ordering};

pub fn near(a: f64, b: f64) -> bool {
    (a - b).abs() < 1e-9
}

/// Build a chapter from paragraphs of words. "|" starts a new sentence.
pub fn chapter_with(title: &str, paras: &[&str], cards: &[usize]) -> Chapter {
    let mut tokens = Vec::new();
    let mut starts = Vec::new();
    let mut sentence = 0;
    for (p, text) in paras.iter().enumerate() {
        let letters: String = text.to_lowercase().chars().filter(|c| c.is_alphabetic()).collect();
        starts.push(Paragraph { start: tokens.len(), hash: asteria_core::stable_hash::stable_hash(&letters).to_string() });
        if cards.contains(&p) {
            tokens.push(Token { tag: Tag::Card, weight: 10.0, sentence, paragraph: p, ..Token::word(text) });
        } else {
            for (i, part) in text.split('|').enumerate() {
                if i > 0 {
                    sentence += 1;
                }
                for word in part.split_whitespace() {
                    let weight = [1.0, 1.3, 2.2, 1.5][tokens.len() % 4];
                    tokens.push(Token { weight, sentence, paragraph: p, ..Token::word(word) });
                }
            }
        }
        sentence += 1;
    }
    tokens.push(Token { tag: Tag::Pause, weight: 6.0, sentence, paragraph: paras.len() - 1, ..Token::default() });
    Chapter::new(title.into(), starts, tokens)
}

pub fn chapter(title: &str, paras: &[&str]) -> Chapter {
    chapter_with(title, paras, &[])
}

pub fn info(chapters: &[Chapter]) -> BookInfo {
    let about = |c: &Chapter| ChapterInfo { title: c.title.clone(), words: c.tokens.len() as i64, weight: c.tokens.iter().map(|t| t.weight).sum() };
    BookInfo { id: "b".into(), title: "B".into(), author: "A".into(), chapters: chapters.iter().map(about).collect(), source: None }
}

pub fn reader_at(chapters: &[Chapter], at: Option<&Position>, wpm: i64) -> Reader {
    let all: Vec<Rc<Chapter>> = chapters.iter().cloned().map(Rc::new).collect();
    Reader::new(info(chapters), at, wpm, move |i| all.get(i).cloned()).expect("a reader")
}

pub fn reader(chapters: &[Chapter]) -> Reader {
    reader_at(chapters, None, 300)
}

pub fn long() -> Chapter {
    let paras: Vec<String> = (0..400).map(|i| format!("word number {i} goes here | and then on")).collect();
    chapter("Long", &paras.iter().map(String::as_str).collect::<Vec<_>>())
}

/// A folder of its own, gone when dropped.
pub struct Folder(pub PathBuf);

impl Folder {
    pub fn new() -> Folder {
        static NEXT: AtomicU32 = AtomicU32::new(0);
        // Not "asteria-<number>": the importer's tidying would take that for its own leftovers.
        let name = format!("asteria-core-test-{}-{}", std::process::id(), NEXT.fetch_add(1, Ordering::Relaxed));
        let path = std::env::temp_dir().join(name);
        std::fs::create_dir_all(&path).unwrap();
        Folder(path)
    }
    pub fn join(&self, name: impl AsRef<Path>) -> PathBuf {
        self.0.join(name)
    }
}

impl Drop for Folder {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

pub fn put(text: &str, file: &Path) {
    std::fs::create_dir_all(file.parent().unwrap()).unwrap();
    std::fs::write(file, text).unwrap();
}
