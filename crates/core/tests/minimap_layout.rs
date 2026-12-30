mod common;
use asteria_core::minimap::{INSET, LINE_HEIGHT, Metrics, MinimapLayout, Rect};
use asteria_core::{Chapter, Paragraph, Tag, Token};
use common::*;
use std::rc::Rc;
use std::time::Instant;

const WIDTH: f64 = 110.0;
const WIDE: f64 = 620.0;

fn strip(c: &Chapter) -> MinimapLayout {
    MinimapLayout::new(Rc::new(c.clone()), WIDTH, Metrics::strip())
}

/// Made-up proportional widths: wide letters, narrow ones, and a width of at least 4.
fn measure(word: &str) -> f64 {
    word.chars().map(|c| f64::from(4 + c as u32 % 7)).sum()
}

fn readable(c: &Chapter) -> MinimapLayout {
    let metrics = Metrics { line_height: 26.0, bar_height: 22.0, space: 5.0, inset: 28.0, measure: Rc::new(measure) };
    MinimapLayout::new(Rc::new(c.clone()), WIDE, metrics)
}

fn mixed() -> Chapter {
    chapter_with(
        "M",
        &[
            "one two three four five six seven eight nine ten eleven twelve | thirteen fourteen fifteen sixteen seventeen",
            "Name: Kim Dokja\nAge: 28 and a long tail of words that has to wrap around the card at least once or twice more",
            "after the card come a few more plain words to close | the chapter",
        ],
        &[1],
    )
}

fn words(c: &Chapter) -> Vec<usize> {
    (0..c.tokens.len()).filter(|&i| c.tokens[i].tag != Tag::Pause).collect()
}

fn rects(layout: &MinimapLayout, i: usize) -> Vec<Rect> {
    layout.rects(i).collect()
}

fn all(layout: &MinimapLayout) -> Vec<Rect> {
    (0..layout.chapter().tokens.len()).flat_map(|i| rects(layout, i)).collect()
}

fn in_order_without_overlap(layout: &MinimapLayout) {
    let all = all(layout);
    for (a, b) in all.iter().zip(&all[1..]) {
        assert!(b.y > a.y || (b.y == a.y && b.x > a.x));
    }
    for (n, a) in all.iter().enumerate() {
        assert!(!all[n + 1..].iter().any(|b| a.intersects(b)), "overlap");
    }
}

fn band_holds_only_its_paragraph(layout: &MinimapLayout) {
    let c = layout.chapter().clone();
    let mine = c.range(37);
    let band = layout.band(mine.start + 2);
    assert!(band.x == 0.0 && band.width == layout.width);
    for i in 0..c.tokens.len() {
        for r in layout.rects(i) {
            assert!(if mine.contains(&i) { band.contains(&r) } else { !band.intersects(&r) });
        }
    }
    assert_eq!(layout.band(mine.start), band);
}

fn every_rect_finds_its_word(layout: &MinimapLayout) {
    for i in 0..layout.chapter().tokens.len() {
        for r in layout.rects(i) {
            let (x, y) = r.center();
            assert_eq!(layout.token_at(x, y), i);
        }
    }
}

#[test]
fn every_word_has_a_place_inside_the_strip() {
    let long = long();
    let layout = strip(&long);
    for (i, token) in long.tokens.iter().enumerate() {
        let rects = rects(&layout, i);
        assert_eq!(rects.is_empty(), token.tag == Tag::Pause);
        for r in rects {
            assert!(r.x >= INSET && r.right() <= WIDTH - INSET);
            assert!(r.y >= 0.0 && r.bottom() <= layout.height);
        }
    }
}

#[test]
fn words_read_in_order() {
    let c = chapter_with("C", &["one two three four five six seven eight nine ten eleven twelve", "a card here"], &[1]);
    for c in [long(), c] {
        in_order_without_overlap(&strip(&c));
    }
}

#[test]
fn a_huge_word_is_clipped() {
    let layout = strip(&chapter("C", &[&format!("small {} after", "x".repeat(300))]));
    let huge = rects(&layout, 1);
    assert_eq!(huge.len(), 1);
    assert!(huge[0].width <= WIDTH - 2.0 * INSET);
    // It gets a line to itself.
    assert!(rects(&layout, 0)[0].y < huge[0].y);
    assert!(rects(&layout, 2)[0].y > huge[0].y);
}

#[test]
fn cards_cover_several_lines() {
    let rects = rects(&strip(&chapter_with("C", &["before", "Name: Kim\nAge: 28", "after"], &[1])), 1);
    assert_eq!(rects.len(), 2);
    assert_ne!(rects[0].y, rects[1].y);
}

#[test]
fn the_band_covers_the_whole_paragraph() {
    band_holds_only_its_paragraph(&strip(&long()));
}

#[test]
fn picking_a_words_rect_finds_that_word() {
    let c = chapter_with("C", &["a b c d e f g h i j k l m n o p q r s t u v w x y z", "Name: Kim\nAge: 28", "end"], &[1]);
    for c in [long(), c] {
        every_rect_finds_its_word(&strip(&c));
    }
}

#[test]
fn picking_empty_space_finds_the_nearest_word() {
    let long = long();
    let layout = strip(&long);
    let w = words(&long);
    assert_eq!(layout.token_at(-50.0, -50.0), w[0]);
    assert_eq!(layout.token_at(500.0, layout.height + 500.0), *w.last().unwrap());
    // The blank line above paragraph 5 belongs to a neighbour, never a pause.
    let r = rects(&layout, long.paragraphs[5].start)[0];
    let hit = layout.token_at(r.center().0, r.y - LINE_HEIGHT);
    assert_ne!(long.tokens[hit].tag, Tag::Pause);
    assert!((rects(&layout, hit)[0].y - r.y).abs() <= LINE_HEIGHT * 2.0);
}

#[test]
fn a_scene_break_adds_one_blank_line() {
    let c = chapter("C", &["one", "two"]);
    let plain = strip(&c);
    let mut tokens = c.tokens.clone();
    tokens.insert(1, Token { tag: Tag::Pause, weight: 2.0, paragraph: 1, ..Token::default() });
    let starts = ["a", "b", "c"].iter().enumerate().map(|(start, h)| Paragraph { start, hash: h.to_string() }).collect();
    let broken = strip(&Chapter::new("C".into(), starts, tokens));
    assert_eq!(rects(&broken, 2)[0].y - rects(&plain, 1)[0].y, LINE_HEIGHT);
    // The chapter-end pause adds nothing.
    assert_eq!(broken.height - plain.height, LINE_HEIGHT);
}

#[test]
fn scroll_moves_only_when_needed() {
    let s = |offset, y| MinimapLayout::scroll(offset, y, 600.0, 2000.0);
    assert_eq!(s(100.0, 400.0), 100.0);
    assert_eq!(s(100.0, 690.0), 150.0);
    assert_eq!(s(100.0, 110.0), 50.0);
    assert_eq!(s(100.0, 1999.0), 1400.0);
    assert_eq!(s(100.0, 0.0), 0.0);
    assert_eq!(MinimapLayout::scroll(30.0, 100.0, 600.0, 500.0), 0.0);
}

// Readable metrics, for the page view

#[test]
fn readable_strip_keeps_every_word_inside_the_margins() {
    for c in [long(), mixed()] {
        let layout = readable(&c);
        for r in all(&layout) {
            assert!(r.x >= 28.0 && r.right() <= WIDE - 28.0);
            assert!(r.y >= 28.0 && r.bottom() <= layout.height);
        }
        assert_eq!(rects(&layout, 0)[0].height, 22.0);
    }
}

#[test]
fn readable_words_read_in_order_without_overlap() {
    for c in [long(), mixed()] {
        in_order_without_overlap(&readable(&c));
    }
}

#[test]
fn readable_words_are_as_wide_as_their_text() {
    let long = long();
    let layout = readable(&long);
    for i in [0, 1, 7, 100] {
        assert_eq!(rects(&layout, i)[0].width, measure(&long.tokens[i].text));
    }
    // One space between neighbours on a line.
    assert_eq!(rects(&layout, 1)[0].x - rects(&layout, 0)[0].right(), 5.0);
}

#[test]
fn readable_band_and_picking_still_work() {
    let long = long();
    let layout = readable(&long);
    band_holds_only_its_paragraph(&layout);
    every_rect_finds_its_word(&layout);
    let w = words(&long);
    assert_eq!(layout.token_at(-50.0, -50.0), w[0]);
    assert_eq!(layout.token_at(5000.0, layout.height + 500.0), *w.last().unwrap());
}

#[test]
fn tokens_in_a_line_band_match_a_brute_force_scan() {
    // Not random from run to run, so a failure can be looked at again.
    let mut seed = 7u64;
    let mut random = |most: f64| {
        seed = seed.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
        (seed >> 33) as f64 / (1u64 << 31) as f64 * most
    };
    for c in [long(), mixed()] {
        let layout = readable(&c);
        for _ in 0..50 {
            let a = random(layout.height + 80.0) - 40.0;
            let b = a + random(400.0);
            let hit: Vec<usize> = (0..c.tokens.len()).filter(|&i| layout.rects(i).any(|r| r.bottom() > a && r.y < b)).collect();
            let expected = hit.first().map_or(0..0, |first| *first..hit[hit.len() - 1] + 1);
            assert_eq!(layout.tokens_in(a, b), expected, "band {a}..<{b}");
        }
    }
}

#[test]
fn a_cards_rect_texts_join_to_its_words() {
    let mixed = mixed();
    let layout = readable(&mixed);
    let card = mixed.paragraphs[1].start;
    let rects = rects(&layout, card);
    assert!(rects.len() > 2);
    let joined: Vec<&str> = (0..rects.len()).flat_map(|n| layout.text(card, n).split(' ')).collect();
    assert_eq!(joined, mixed.tokens[card].text.split([' ', '\n']).collect::<Vec<_>>());
    assert_eq!(layout.text(0, 0), mixed.tokens[0].text);
    // Each line's text fits the rect drawn for it.
    for (n, r) in rects.iter().enumerate() {
        let words: Vec<&str> = layout.text(card, n).split(' ').collect();
        let w: f64 = words.iter().map(|w| measure(w)).sum::<f64>() + (words.len() - 1) as f64 * 5.0;
        assert!((w - r.width).abs() < 0.001);
    }
}

#[test]
fn a_big_chapter_lays_out_quickly() {
    let paras: Vec<String> = (0..7000).map(|i| format!("word number {i} goes here | and then on")).collect();
    let big = Rc::new(chapter("Big", &paras.iter().map(String::as_str).collect::<Vec<_>>()));
    assert!(big.tokens.len() > 50_000);
    let metrics = Metrics { line_height: 26.0, bar_height: 22.0, space: 5.0, inset: 28.0, measure: Rc::new(measure) };
    let began = Instant::now();
    let layout = MinimapLayout::new(big, WIDE, metrics);
    let ms = began.elapsed().as_secs_f64() * 1000.0;
    assert!(layout.height > 1000.0);
    // 60 ms is the budget in release; a debug build is slower.
    assert!(ms < if cfg!(debug_assertions) { 600.0 } else { 60.0 }, "{ms} ms");
}
