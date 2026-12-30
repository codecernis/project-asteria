//! A place comes from progress.json, which can be edited by hand. Whatever numbers it holds, the player must land on
//! a real word.

mod common;
use asteria_core::Position;
use common::*;
use std::rc::Rc;

const MOST: &str = "9223372036854775807";
const LEAST: &str = "-9223372036854775808";

fn landing(chapter: &str, paragraph: &str, word: &str) -> usize {
    let json = format!(r#"{{"chapter":{chapter},"chapterTitle":"Long","paragraph":{paragraph},"word":{word},"hash":"x","context":["word","number","goes","here"]}}"#);
    let p: Position = serde_json::from_str(&json).unwrap();
    let long = Rc::new(long());
    let count = long.tokens.len();
    let info = info(&[(*long).clone(), (*long).clone()]);
    let (chapter, token) = p.resolve(&info, &move |i| (i < 2).then(|| long.clone())).expect("a place");
    assert!(chapter < 2 && token < count);
    chapter
}

#[test]
fn a_huge_chapter_number_resolves_to_the_nearest_chapter() {
    assert_eq!(landing(MOST, "0", "0"), 1);
}

#[test]
fn a_negative_chapter_number_resolves_to_the_first() {
    assert_eq!(landing(LEAST, "0", "0"), 0);
}

#[test]
fn an_absurd_paragraph_number_doesnt_crash() {
    landing("0", LEAST, "0");
    landing("0", MOST, "0");
}

#[test]
fn an_absurd_word_number_doesnt_crash() {
    landing("0", "0", MOST);
    landing("0", "0", LEAST);
}
