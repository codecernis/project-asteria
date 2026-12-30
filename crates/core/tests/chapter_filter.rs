use asteria_core::chapter_filter::matches;
use std::time::{Duration, Instant};

fn titles() -> Vec<String> {
    (1..=130).map(|n| format!("Chapter {n}")).collect()
}

#[test]
fn a_blank_query_keeps_every_chapter_in_order() {
    let all: Vec<usize> = (0..130).collect();
    assert_eq!(matches("", &titles()), all);
    assert_eq!(matches("  ", &titles()), all);
}

#[test]
fn a_number_finds_that_chapter_then_its_neighbours_by_prefix() {
    let found = matches("12", &titles());
    assert_eq!(found[0], 11);
    assert_eq!(found[1..=10], (119..=128).collect::<Vec<_>>());
    // Then titles that merely contain it: "Chapter 112".
    assert!(found.last() == Some(&111) && found.len() == 12);
}

#[test]
fn a_number_also_matches_titles_containing_it() {
    let named = ["Prologue", "Two", "Part 12 begins", "Four"];
    assert_eq!(matches("2", &named), [1, 2]);
    assert_eq!(matches("12", &named), [2]);
}

#[test]
fn a_titles_own_number_beats_its_row() {
    let offset = ["Prologue", "Chapter 1: Crimson", "Chapter 2: Situation", "Chapter 3: Melissa"];
    assert_eq!(matches("2", &offset), [2, 1]);
    let mut part: Vec<String> = (1..=30).map(|n| format!("Chapter {n}")).collect();
    part.push("Chapter 31: In Modern Day (12)".into());
    assert_eq!(matches("12", &part), [11, 30]);
}

#[test]
fn words_match_in_any_order_ignoring_case_and_accents() {
    let named = ["The Café Murder", "Murder at Sea", "Café Society"];
    assert_eq!(matches("cafe", &named), [0, 2]);
    assert_eq!(matches("MURDER the", &named), [0]);
    assert_eq!(matches("murder cafe", &named), [0]);
}

#[test]
fn nothing_matching_gives_nothing() {
    assert!(matches("zebra", &titles()).is_empty());
    assert!(matches("999", &titles()).is_empty());
}

#[test]
fn fifteen_hundred_titles_are_fast() {
    let many: Vec<String> = (1..=1500).map(|n| format!("Chapter {n}: the long road home")).collect();
    assert_eq!(matches("12", &many)[0], 11);
    // Best of ten: other tests run at the same time.
    let best = (0..10)
        .map(|_| {
            let began = Instant::now();
            matches("12", &many);
            began.elapsed()
        })
        .min();
    assert!(best.unwrap() < Duration::from_millis(10));
}
