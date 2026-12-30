mod common;
use asteria_core::{Chapter, Library, Paragraph, Place, Position, Progress, Tag, Token};
use common::*;

const A: &str = "The first paragraph sets the scene for everyone";
const B: &str = "Klein pinched his forehead and looked at the crimson moon";
const C: &str = "Nobody in the room dared to speak a single word";

fn resolved(p: &Position, chapters: &[Chapter]) -> (usize, String) {
    let r = reader_at(chapters, Some(p), 300);
    (r.chapter_index(), r.token().text.clone())
}

#[test]
fn same_pack_same_word() {
    let book = [chapter("1", &[A, B, C])];
    let index = book[0].paragraphs[1].start + 4;
    assert_eq!(reader_at(&book, Some(&Position::new(0, &book[0], index)), 300).index(), index);
}

/// Every word comes back to itself. The silent pause that ends a paragraph comes back to the word before it.
#[test]
fn every_place_comes_back_to_its_word() {
    let mut words = Vec::new();
    let mut starts = Vec::new();
    for (paragraph, text) in [A, B, C].iter().enumerate() {
        starts.push(Paragraph { start: words.len(), hash: format!("h{paragraph}") });
        words.extend(text.split(' ').map(|w| Token { paragraph, ..Token::word(w) }));
        words.push(Token { tag: Tag::Pause, paragraph, ..Token::default() });
    }
    let book = [Chapter::new("1".into(), starts, words.clone())];
    for (i, token) in words.iter().enumerate() {
        let back = reader_at(&book, Some(&Position::new(0, &book[0], i)), 300).index();
        assert_eq!(back, if token.tag == Tag::Pause { i - 1 } else { i }, "token {i}");
    }
}

#[test]
fn paragraph_moved() {
    let old = chapter("1", &["Read at site", "Note", A, B, C]);
    let p = Position::new(0, &old, old.paragraphs[3].start + 3);
    assert_eq!(resolved(&p, &[chapter("1", &[A, B, C])]).1, "forehead");
}

#[test]
fn paragraph_edited() {
    let edited = format!("{B} NOTE 1 removed later");
    let old = chapter("1", &[A, &edited, C]);
    let p = Position::new(0, &old, old.paragraphs[1].start + 8);
    assert_eq!(resolved(&p, &[chapter("1", &["New opening line here", A, B, C])]).1, "crimson");
}

#[test]
fn chapter_moved_far_away() {
    let moon = chapter("Moon", &[A, B, C]);
    let p = Position::new(25, &moon, 10);
    let mut book = vec![moon];
    book.extend((0..30).map(|i| chapter(&format!("Filler {i}"), &[&format!("nothing to see in here {i}")])));
    assert_eq!(resolved(&p, &book).0, 0);
}

#[test]
fn chapter_gone() {
    let p = Position::new(99, &chapter("Lost", &[A, B]), 12);
    assert_eq!(resolved(&p, &[chapter("1", &[C])]).0, 0);
}

#[test]
fn a_short_line_does_not_match_in_another_chapter() {
    let old = chapter("Two", &[A, "Yes", B]);
    let p = Position::new(1, &old, old.paragraphs[1].start);
    let found = resolved(&p, &[chapter("One", &["Yes", C]), chapter("Two", &[A, "Yes indeed", B])]);
    assert_eq!(found.0, 1);
}

#[test]
fn progress_round_trips() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    assert_eq!(library.load_progress(), Progress::default());
    assert!(library.books().is_empty());
    let mut progress = Progress { wpm: 450, minimap_hidden: Some(true), ..Progress::default() };
    let position = Position::new(0, &chapter("1", &[A]), 2);
    progress.places.insert("b".into(), Place { position, fraction: 0.5, updated: 1.0, wpm: None });
    library.save_progress(&progress).unwrap();
    assert_eq!(library.load_progress(), progress);
}

#[test]
fn a_version_one_progress_file_still_loads() {
    let root = Folder::new();
    let v1 = r#"{"places":{"b":{"fraction":0.5,"position":{"chapter":3,"chapterTitle":"T","context":["a"],"hash":"h","paragraph":2,"word":1},"updated":1}},"wpm":400}"#;
    put(v1, &root.join("progress.json"));
    let progress = Library::new(&root.0).load_progress();
    assert_eq!(progress.wpm, 400);
    assert_eq!(progress.minimap_hidden, None);
    let place = &progress.places["b"];
    assert_eq!(place.fraction, 0.5);
    assert_eq!(place.position.chapter, 3);
    assert_eq!(place.position.paragraph, 2);
    assert_eq!(place.position.word, 1);
    assert_eq!(place.position.hash, "h");
}
