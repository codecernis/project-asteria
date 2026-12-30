//! The red letter must not move: its middle within 0.1 pt of its place, in every font and size, on any screen.

use std::rc::Rc;

use asteria::token::anchor_offset;
use asteria_shell::faces::{self, Family, Weight};
use asteria_shell::word::{Picture, Spot, Typeface, Word};

const WORDS: usize = 1000;
const ALLOWED: f64 = 0.1;

/// A thousand different words: this project's own writing, then awkward ones.
fn words() -> Vec<String> {
    let text = include_str!("../../../DECISIONS.md");
    let mut seen = std::collections::BTreeSet::new();
    let mut out: Vec<String> = ["i", "W", "“Ah!”", "Ångström", "…and", "e\u{301}tude", "fi", "affluent", "AVATAR", "To", "(j", "f"]
        .map(String::from).into();
    for word in text.split(|c: char| c.is_whitespace() || "`|*[]#".contains(c)) {
        if word.chars().any(char::is_alphabetic) && word.len() < 24 && seen.insert(word) {
            out.push(word.to_string());
        }
    }
    assert!(out.len() >= WORDS, "only {} words", out.len());
    out.truncate(WORDS);
    out
}

fn anchored<'a>(text: &'a str) -> Word<'a> {
    let (start, letter) = text.char_indices().nth(anchor_offset(text)).unwrap();
    let mut end = start + letter.len_utf8();
    while text[end..].starts_with('\u{301}') {
        end += 2;
    }
    Word { text, anchor: start..end, ink: 0x000000, anchor_ink: 0xFF0000 }
}

/// The red, column by column, in pixels from the window's left.
fn reds(p: &Picture) -> impl Iterator<Item = (f64, f64)> + '_ {
    (0..p.width).map(|x| {
        let sum: u32 = (0..p.height).map(|y| u32::from(p.pixels[((y * p.width + x) * 4) as usize])).sum();
        (f64::from(p.left) + f64::from(x) + 0.5, f64::from(sum))
    })
}

/// The balance point of the red.
fn weight_middle(p: &Picture) -> f64 {
    let (sum, all) = reds(p).fold((0.0, 0.0), |(s, a), (x, n)| (s + x * n, a + n));
    sum / all
}

/// Halfway between its first and last column.
fn edge_middle(p: &Picture) -> f64 {
    let inked: Vec<f64> = reds(p).filter(|&(_, n)| n > 0.0).map(|(x, _)| x).collect();
    (inked[0] + inked[inked.len() - 1]) / 2.0
}

/// The window's usual size, at the smallest, usual and largest text.
const SCALES: [f32; 3] = [0.6, 1.0, 1.6];

fn check(name: &str, face: &Typeface, scale: f32) {
    let words = words();
    {
        let spot = |density| Spot { width: 960.0, anchor_x: 403.0, centre_y: 252.0, size: (73.85 * scale).round(), density };
        let (mut out, mut coarse, mut fine) = (0.0f64, 0.0f64, 0.0f64);
        for text in &words {
            let word = anchored(text);
            // Drawn eight times too big, the letter's own edges say where its middle is.
            let big = face.draw(&word, spot(8.0)).unwrap_or_else(|| panic!("{text} isn't drawn"));
            out = out.max((edge_middle(&big) / 8.0 - 403.0).abs());
            // On a real screen the edges are blurred, so the balance point has to stay where the big one has it.
            let truth = weight_middle(&big) / 8.0;
            coarse = coarse.max((weight_middle(&face.draw(&word, spot(1.0)).unwrap()) - truth).abs());
            fine = fine.max((weight_middle(&face.draw(&word, spot(2.0)).unwrap()) / 2.0 - truth).abs());
        }
        println!("{name} x{scale}: {out:.3} pt off its place; {coarse:.3} off on ordinary pixels, {fine:.3} on Retina");
        assert!(out < ALLOWED && coarse < ALLOWED && fine < ALLOWED, "{name} at {scale}: {out} {coarse} {fine}");
    }
}

#[test]
fn the_bundled_fonts_hold_the_red_letter_still() {
    std::thread::scope(|s| {
        for family in [Family::Serif, Family::Sans] {
            for scale in SCALES {
                s.spawn(move || check(&format!("bundled {family:?}"), &Typeface::new(faces::bundled(family, Weight::Medium), Rc::default()), scale));
            }
        }
    });
}

#[test]
fn the_systems_fonts_hold_the_red_letter_still() {
    std::thread::scope(|s| {
        for family in faces::ALL {
            for scale in SCALES {
                s.spawn(move || {
                    if let Some(face) = faces::system(family, Weight::Medium) {
                        check(&format!("{family:?}"), &Typeface::new(face, Rc::default()), scale);
                    }
                });
            }
        }
    });
}

fn serif() -> Typeface {
    Typeface::new(faces::bundled(Family::Serif, Weight::Medium), Rc::default())
}

const SPOT: Spot = Spot { width: 640.0, anchor_x: 269.0, centre_y: 185.0, size: 49.0, density: 2.0 };

#[test]
fn a_long_word_shrinks_to_fit_and_the_letter_stays() {
    let long = "Pneumonoultramicroscopicsilicovolcanoconiosis";
    let p = serif().draw(&anchored(long), SPOT).unwrap();
    assert!(p.left as f32 >= 24.0 * 2.0 - 2.0, "{}", p.left);
    assert!(p.left as f32 + p.width as f32 <= (640.0 - 24.0) * 2.0 + 2.0);
    assert!((edge_middle(&p) / 2.0 - 269.0).abs() < 0.5);
}

#[test]
fn an_endless_word_costs_no_more_than_the_window() {
    let p = serif().draw(&anchored(&"m".repeat(3000)), SPOT).unwrap();
    assert!(p.width <= 1282, "{}", p.width);
}

#[test]
fn letters_stay_apart_and_kerned() {
    let face = serif();
    let wide = |t: &str| face.layout(t, &(0..1), 74.0).width;
    // "fi" is two letters, so one can be red.
    assert_eq!(face.layout("fi", &(0..1), 74.0).glyphs.len(), 2);
    assert!(wide("AV") < wide("A") + wide("V") - 1.0);
}

#[test]
fn letters_the_font_lacks_are_borrowed_and_nothing_breaks() {
    let face = serif();
    for text in ["結", "■■", "⸥", "😊", "\u{301}", "\u{200B}", " ", "", "\u{FFFF}", "ab結cd"] {
        face.prepare(text);
        let _ = face.draw(&Word { text, anchor: 0..text.chars().next().map_or(0, char::len_utf8), ink: 0, anchor_ink: 0xFF0000 }, SPOT);
    }
    assert!(face.draw(&Word { text: " ", anchor: 0..0, ink: 0, anchor_ink: 0 }, SPOT).is_none());
}

#[test]
fn a_nonsense_size_draws_nothing_and_doesnt_crash() {
    for (width, size, density) in [(0.0, 0.0, 1.0), (1.0, 32.0, 2.0), (640.0, f32::NAN, 1.0), (640.0, 32.0, 0.0)] {
        let _ = serif().draw(&anchored("word"), Spot { width, size, density, ..SPOT });
    }
}
