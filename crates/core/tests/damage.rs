//! Files that are damaged or can't be read: nothing of the reader's may be lost, and no pack may crash the app.

mod common;
use asteria_core::{Chapter, Library};
use common::*;
use std::fs;
use std::os::unix::fs::PermissionsExt;

const GOOD: &str = r#"{"fraction":0.5,"position":{"chapter":3,"chapterTitle":"T","context":["a"],"hash":"h","paragraph":2,"word":1},"updated":1,"wpm":410}"#;

struct Home(Folder);

impl Home {
    fn new() -> Home {
        Home(Folder::new())
    }
    fn library(&self) -> Library {
        Library::new(&self.0.0)
    }
    fn put(&self, text: &str, name: &str) {
        put(text, &self.0.join(name));
    }
    fn text(&self, name: &str) -> String {
        fs::read_to_string(self.0.join(name)).unwrap()
    }
    fn names(&self) -> Vec<String> {
        fs::read_dir(&self.0.0).unwrap().map(|e| e.unwrap().file_name().into_string().unwrap()).collect()
    }
    /// What every kept copy of a file holds.
    fn copies(&self, name: &str) -> Vec<String> {
        let start = format!("{name}.damaged");
        let mut all: Vec<String> = self.names().iter().filter(|n| n.starts_with(&start)).map(|n| self.text(n)).collect();
        all.sort();
        all
    }
    fn mode(&self, bits: u32, name: &str) {
        fs::set_permissions(self.0.join(name), fs::Permissions::from_mode(bits)).unwrap();
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        self.mode(0o700, "");
    }
}

#[test]
fn a_second_damaged_file_doesnt_replace_the_first_copy() {
    let home = Home::new();
    for text in ["first {", "second {"] {
        home.put(text, "progress.json");
        home.put(text, "settings.json");
        let mut library = home.library();
        let progress = library.open_progress().value;
        library.save_progress(&progress).unwrap();
        let settings = library.open_settings().value;
        library.save_settings(&settings).unwrap();
    }
    assert_eq!(home.copies("progress"), ["first {", "second {"]);
    assert_eq!(home.copies("settings"), ["first {", "second {"]);
}

#[test]
fn opening_the_same_damaged_file_twice_keeps_one_copy() {
    let home = Home::new();
    home.put("{", "progress.json");
    let mut library = home.library();
    assert!(library.open_progress().problem.is_some());
    assert!(library.open_progress().problem.is_some());
    assert_eq!(home.copies("progress"), ["{"]);
}

#[test]
fn a_file_that_cant_be_read_is_never_replaced() {
    let home = Home::new();
    let places = format!(r#"{{"places":{{"b":{GOOD}}},"wpm":450}}"#);
    home.put(&places, "progress.json");
    home.put(r#"{"defaultWpm":420}"#, "settings.json");
    home.mode(0, "progress.json");
    home.mode(0, "settings.json");
    let mut library = home.library();
    let (progress, settings) = (library.open_progress(), library.open_settings());
    assert!(progress.problem.is_some() && settings.problem.is_some());
    // It may be readable again by the time something is saved. What was loaded is still empty.
    home.mode(0o600, "progress.json");
    home.mode(0o600, "settings.json");
    assert!(library.save_progress(&progress.value).is_err());
    assert!(library.save_settings(&settings.value).is_err());
    assert_eq!(home.text("progress.json"), places);
    assert_eq!(home.text("settings.json"), r#"{"defaultWpm":420}"#);
    // Opening it again is the way out.
    let again = library.open_progress().value;
    assert_eq!(again.wpm, 450);
    library.save_progress(&again).unwrap();
}

#[test]
fn a_damaged_file_that_cant_be_copied_is_never_replaced() {
    let home = Home::new();
    home.put("{", "progress.json");
    home.mode(0o500, "");
    let mut library = home.library();
    let opened = library.open_progress();
    assert!(opened.problem.is_some());
    home.mode(0o700, "");
    assert!(library.save_progress(&opened.value).is_err());
    assert_eq!(home.text("progress.json"), "{");
}

#[test]
fn one_damaged_place_doesnt_take_the_others() {
    let home = Home::new();
    let text = format!(r#"{{"minimapHidden":true,"places":{{"bad":{{"fraction":"x"}},"good":{GOOD}}},"wpm":450}}"#);
    home.put(&text, "progress.json");
    let opened = home.library().open_progress();
    assert_eq!(opened.value.places.keys().collect::<Vec<_>>(), ["good"]);
    assert_eq!(opened.value.places["good"].wpm, Some(410));
    assert!(opened.value.wpm == 450 && opened.value.minimap_hidden == Some(true));
    assert!(opened.problem.is_some());
    assert_eq!(home.copies("progress"), [text]);
}

#[test]
fn a_fresh_home_and_a_good_file_have_no_problem() {
    let home = Home::new();
    let mut library = home.library();
    assert!(library.open_progress().problem.is_none() && library.open_settings().problem.is_none());
    home.put(&format!(r#"{{"places":{{"b":{GOOD}}},"wpm":450}}"#), "progress.json");
    assert!(library.open_progress().problem.is_none());
    assert!(home.copies("progress").is_empty());
}

/// Looking at the files, as the library screen does, changes nothing on disk.
#[test]
fn looking_at_a_damaged_file_writes_nothing() {
    let home = Home::new();
    home.put("{", "progress.json");
    let library = home.library();
    library.access();
    library.load_progress();
    library.settings();
    assert_eq!(home.names(), ["progress.json"]);
}

// Packs

fn decode(starts: &[usize], tokens: &[String]) -> Result<Chapter, serde_json::Error> {
    let paragraphs: Vec<String> = starts.iter().map(|s| format!(r#"{{"start":{s},"hash":"h"}}"#)).collect();
    let json = format!(r#"{{"format_version":1,"title":"t","paragraphs":[{}],"tokens":[{}]}}"#, paragraphs.join(","), tokens.join(","));
    serde_json::from_str(&json)
}

fn full(paragraph: i64, anchor: i64, extra: &str) -> String {
    format!(r#"["a","normal",{anchor},1,0,{paragraph},0{extra}]"#)
}

fn word(paragraph: i64) -> String {
    full(paragraph, 0, "")
}

#[test]
fn a_whole_chapter_still_decodes() {
    let c = decode(&[0, 2], &[word(0), word(0), word(1)]).unwrap();
    assert!(c.range(0) == (0..2) && c.range(1) == (2..3));
}

#[test]
fn a_chapter_that_doesnt_add_up_is_refused() {
    let wrong: [(&str, &[usize], Vec<String>); 8] = [
        ("starts out of order", &[2, 0], vec![word(0), word(0), word(1)]),
        ("a paragraph with no words", &[0, 1, 1], vec![word(0), word(2)]),
        ("words before the first paragraph", &[1], vec![word(0), word(0)]),
        ("a word in a paragraph that isn't there", &[0], vec![word(7)]),
        ("a word in a negative paragraph", &[0], vec![word(-1)]),
        ("a word in another paragraph's place", &[0, 1], vec![word(1), word(0)]),
        ("a negative anchor", &[0], vec![full(0, -1, "")]),
        ("one value too many", &[0], vec![full(0, 0, ",9")]),
    ];
    for (what, starts, tokens) in wrong {
        assert!(decode(starts, &tokens).is_err(), "{what}");
    }
}

#[test]
fn a_chapter_whose_first_paragraph_starts_late_is_refused() {
    assert!(decode(&[2], &[word(-1), word(-1), word(0)]).is_err());
}
