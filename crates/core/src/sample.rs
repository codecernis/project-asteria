//! A few made-up lines for Settings to read out, timed as the importer would.

use crate::pacing::{Pacing, length_factor};
use crate::pack::{BookInfo, Chapter, ChapterInfo, Paragraph, Tag, Token};
use crate::reader::Reader;
use std::rc::Rc;

pub const TEXT: &str = "The gate opened, slowly, onto the same quiet street. No one was there. “You're late,” said the lamp. She had not expected it to talk; lamps rarely did. Extraordinary, she thought, and went home.";

pub fn chapter() -> Chapter {
    let mut tokens = Vec::new();
    let mut sentence = 0;
    for word in TEXT.split(' ') {
        let last = word.chars().rfind(|c| !matches!(c, '“' | '”'));
        let rest = match last {
            Some('.') => 2.2,
            Some(';') => 1.8,
            Some(',') => 1.5,
            _ => 1.0,
        };
        let places: Vec<usize> = word.chars().enumerate().filter(|(_, c)| c.is_alphabetic()).map(|(i, _)| i).collect();
        let anchor = match places.len() {
            0 => 0,
            1 => places[0],
            n => places[((n + 2) / 4).min(4)],
        };
        tokens.push(Token { anchor, weight: length_factor(word) * rest, sentence, ..Token::word(word) });
        if last == Some('.') {
            sentence += 1;
        }
    }
    tokens.push(Token { tag: Tag::Pause, weight: 4.0, sentence, ..Token::default() });
    Chapter::new("Sample".into(), vec![Paragraph { start: 0, hash: String::new() }], tokens)
}

pub fn reader(wpm: i64, pacing: Pacing, ramp: bool) -> Option<Reader> {
    let chapter = Rc::new(chapter());
    let info = BookInfo {
        id: "sample".into(),
        title: "Sample".into(),
        author: String::new(),
        chapters: vec![ChapterInfo { title: "Sample".into(), words: chapter.tokens.len() as i64, weight: 1.0 }],
        source: None,
    };
    let mut reader = Reader::new(info, None, wpm, move |i| (i == 0).then(|| chapter.clone()))?;
    reader.set_pacing(pacing);
    reader.ramp_enabled = ramp;
    Some(reader)
}
