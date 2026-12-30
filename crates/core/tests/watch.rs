mod common;
use asteria_core::watch::{Listing, WatchState};
use asteria_core::Library;
use common::*;
use std::path::Path;

fn list(files: &[(&str, &str)]) -> Listing {
    files.iter().map(|(a, b)| (a.to_string(), b.to_string())).collect()
}

fn state(seen: &[(&str, &str)]) -> WatchState {
    WatchState::new(list(seen))
}

#[test]
fn existing_files_are_not_new() {
    let mut state = state(&[]);
    state.adopt(list(&[("a.epub", "10-1")]));
    assert!(state.look(&list(&[("a.epub", "10-1")]), 0.0).is_empty());
    assert!(!state.is_waiting());
}

#[test]
fn a_file_is_handed_over_only_when_two_looks_agree() {
    let mut state = state(&[]);
    assert!(state.look(&list(&[("a.epub", "10-1")]), 0.0).is_empty());
    assert!(state.is_waiting());
    // Still growing: the first look is forgotten.
    let grown = list(&[("a.epub", "20-2")]);
    assert!(state.look(&grown, 1.0).is_empty());
    assert_eq!(state.look(&grown, 2.0), ["a.epub"]);
    assert_eq!(state.seen()["a.epub"], "20-2");
    assert!(!state.is_waiting());
    // Once only.
    assert!(state.look(&grown, 3.0).is_empty());
}

#[test]
fn a_file_that_changes_afterwards_is_new_again() {
    let mut state = state(&[("a.epub", "10-1")]);
    let changed = list(&[("a.epub", "11-5")]);
    assert!(state.look(&changed, 0.0).is_empty());
    assert_eq!(state.look(&changed, 1.0), ["a.epub"]);
}

#[test]
fn two_looks_too_close_together_prove_nothing() {
    let mut state = state(&[]);
    let there = list(&[("a.epub", "10-1")]);
    // An event right after the first look: the file hasn't had time to grow, so it can't be called finished.
    for soon in [0.0, 0.05, 0.5] {
        assert!(state.look(&there, soon).is_empty());
    }
    assert_eq!(state.look(&there, 1.0), ["a.epub"]);
}

#[test]
fn a_growing_file_restarts_the_clock() {
    let mut state = state(&[]);
    state.look(&list(&[("a.epub", "10-1")]), 0.0);
    let grown = list(&[("a.epub", "20-2")]);
    assert!(state.look(&grown, 1.0).is_empty());
    assert!(state.look(&grown, 1.5).is_empty());
    assert_eq!(state.look(&grown, 2.0), ["a.epub"]);
}

#[test]
fn files_that_are_gone_are_dropped() {
    let mut state = state(&[("a.epub", "10-1"), ("b.epub", "5-1")]);
    state.look(&list(&[("a.epub", "10-1")]), 0.0);
    assert_eq!(*state.seen(), list(&[("a.epub", "10-1")]));
    // Put back unchanged, it counts as new.
    let both = list(&[("a.epub", "10-1"), ("b.epub", "5-1")]);
    assert!(state.look(&both, 0.0).is_empty());
    assert_eq!(state.look(&both, 1.0), ["b.epub"]);
}

#[test]
fn a_file_that_vanishes_while_waiting_is_forgotten() {
    let mut state = state(&[]);
    let there = list(&[("a.epub", "10-1")]);
    state.look(&there, 0.0);
    state.look(&list(&[]), 1.0);
    assert!(!state.is_waiting());
    assert!(state.look(&there, 2.0).is_empty());
}

#[test]
fn adopting_marks_everything_seen_and_forgets_the_rest() {
    let mut state = state(&[("old.epub", "1-1")]);
    state.look(&list(&[("a.epub", "10-1")]), 0.0);
    let now = list(&[("a.epub", "10-1"), ("b.epub", "7-3")]);
    state.adopt(now.clone());
    assert_eq!(*state.seen(), now);
    assert!(!state.is_waiting());
}

#[test]
fn unseen_lists_what_a_look_would_watch() {
    let state = state(&[("a.epub", "10-1")]);
    assert_eq!(state.unseen(&list(&[("a.epub", "10-1"), ("b.epub", "1-1")])), ["b.epub"]);
}

#[test]
fn scan_keeps_top_level_epubs_in_any_case() {
    let dir = Folder::new();
    for name in ["a.epub", "B.EPUB", "c.pdf", ".hidden.epub", "d.epub.part", "sub/e.epub"] {
        put("x", &dir.join(name));
    }
    std::fs::create_dir(dir.join("Folder.epub")).unwrap();
    let found = WatchState::scan(&dir.0).unwrap();
    assert_eq!(found.keys().collect::<Vec<_>>(), ["B.EPUB", "a.epub"]);
    assert!(found["a.epub"].starts_with("1-"));
}

#[test]
fn scan_of_a_missing_folder_is_nil() {
    assert!(WatchState::scan(&Folder::new().join("gone")).is_none());
}

#[test]
fn folder_inside_another() {
    let lib = Path::new("/tmp/a/Books");
    assert!(Library::is_inside(lib, lib));
    assert!(Library::is_inside(Path::new("/tmp/a/Books/more/deep"), lib));
    assert!(!Library::is_inside(Path::new("/tmp/a/Books2"), lib));
    assert!(!Library::is_inside(Path::new("/tmp/a"), lib));
}

#[test]
fn a_folder_not_made_yet_is_judged_through_symlinks() {
    let (real, other) = (Folder::new(), Folder::new());
    let link = other.join("link");
    std::os::unix::fs::symlink(&real.0, &link).unwrap();
    assert!(Library::is_inside(&link.join("later/deeper"), &real.0));
    assert!(Library::is_inside(&real.join("later"), &link));
    assert!(!Library::is_inside(&link.join("x"), &real.join("y")));
}

#[test]
fn default_folder_is_books_in_the_home() {
    assert!(Library::new(&Folder::new().0).default_folder().ends_with("books"));
}
