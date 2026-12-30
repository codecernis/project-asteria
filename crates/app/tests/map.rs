//! The strip beside the page.

use std::rc::Rc;

use asteria_app::map::Map;
use asteria_core::{Chapter, Paragraph, Token};

#[test]
fn a_map_made_before_its_window_has_a_height_is_not_left_scrolled() {
    let tokens: Vec<Token> = (0..400).map(|i| Token { text: "word".into(), paragraph: i, sentence: i as i64, ..Token::default() }).collect();
    let chapter = Rc::new(Chapter::new("One".into(), (0..400).map(|start| Paragraph { start, hash: String::new() }).collect(), tokens));
    // A word that's already in sight at the top of a full-height strip.
    let mut ready = Map::new(chapter.clone(), 600.0);
    ready.go(20);
    assert_eq!(ready.offset(), 0.0);
    let mut early = Map::new(chapter, 0.0);
    early.go(20);
    early.resize(600.0);
    assert_eq!(early.offset(), 0.0);
    // One that's further down than the strip is tall still scrolls into sight, and a smaller window keeps it there.
    early.go(390);
    assert!(early.offset() > 0.0);
}
