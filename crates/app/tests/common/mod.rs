#![allow(dead_code)]
//! A throwaway library of made-up books.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, Ordering};

use asteria_app::model::Model;
use asteria_core::Library;

/// A folder of its own, gone when dropped.
pub struct Home(pub PathBuf);

impl Home {
    pub fn new() -> Home {
        static NEXT: AtomicU32 = AtomicU32::new(0);
        let name = format!("asteria-app-test-{}-{}", std::process::id(), NEXT.fetch_add(1, Ordering::Relaxed));
        let path = std::env::temp_dir().join(name);
        std::fs::create_dir_all(&path).unwrap();
        Home(path)
    }

    /// With books of this many chapters each: "a", "b"…
    pub fn with(books: &[usize]) -> Home {
        let home = Home::new();
        for (i, &chapters) in books.iter().enumerate() {
            let id = char::from(b'a' + i as u8).to_string();
            pack(&home.0.join("books"), &id, &format!("Book {id}"), chapters);
        }
        home
    }

    pub fn model(&self) -> Model {
        Model::new(Library::new(&self.0))
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

pub const WORDS: usize = 60;

/// Each chapter is three paragraphs of twenty words, five to a sentence, then the silence that ends it.
pub fn pack(books: &Path, id: &str, title: &str, chapters: usize) {
    let folder = books.join(id);
    std::fs::create_dir_all(folder.join("chapters")).unwrap();
    let about: Vec<String> = (0..chapters).map(|c| format!(r#"{{"title":"Chapter {}","words":{WORDS},"weight":{}}}"#, c + 1, WORDS + 6)).collect();
    let book = format!(r#"{{"format_version":1,"id":"{id}","title":"{title}","author":"A","chapters":[{}]}}"#, about.join(","));
    std::fs::write(folder.join("book.json"), book).unwrap();
    for c in 0..chapters {
        let mut tokens: Vec<String> = (0..WORDS).map(|i| format!(r#"["{id}{c}w{i}","normal",0,1,{},{},0]"#, i / 5, i / 20)).collect();
        tokens.push(format!(r#"["","pause",0,6,{},2,0]"#, WORDS / 5));
        let chapter = format!(
            r#"{{"format_version":1,"title":"Chapter {}","paragraphs":[{{"start":0,"hash":"h{c}0"}},{{"start":20,"hash":"h{c}1"}},{{"start":40,"hash":"h{c}2"}}],"tokens":[{}]}}"#,
            c + 1, tokens.join(","));
        std::fs::write(chapter_file(&folder, c), chapter).unwrap();
    }
}

pub fn chapter_file(folder: &Path, c: usize) -> PathBuf {
    folder.join("chapters").join(format!("{c:04}.json"))
}
