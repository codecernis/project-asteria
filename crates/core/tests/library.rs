mod common;
use asteria_core::settings::{LARGEST_TEXT, SMALLEST_TEXT, TEXT_STEP};
use asteria_core::*;
use common::*;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;

/// A two-chapter pack, as the importer writes it.
fn pack(id: &str, title: &str, folder: &Path, extra: &str) {
    let book = format!(r#"{{"format_version":1,"id":"{id}","title":"{title}","author":"A","chapters":[{{"title":"One","words":3,"weight":3}},{{"title":"Two","words":3,"weight":9}}]{extra}}}"#);
    put(&book, &folder.join(id).join("book.json"));
}

fn chapter_json(title: &str) -> String {
    format!(r#"{{"format_version":1,"title":"{title}","paragraphs":[{{"start":0,"hash":"h"}}],"tokens":[["Go","normal",0,1,0,0,0],["on","normal",0,1,0,0,0]]}}"#)
}

fn ids(library: &Library) -> Vec<String> {
    library.books().into_iter().map(|b| b.id).collect()
}

// Settings

#[test]
fn settings_round_trip() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    assert_eq!(library.settings(), Settings::default());
    let mut s = Settings {
        default_wpm: Some(420),
        ramp_up: false,
        watch_folder: Some("/Users/k/Drop é".into()),
        watching: true,
        seen: [("a.epub".to_string(), "10-20".to_string())].into(),
        ..Settings::default()
    };
    s.set_text_scale(1.3);
    library.save_settings(&s).unwrap();
    assert_eq!(library.settings(), s);
}

#[test]
fn settings_defaults() {
    let s = Settings::default();
    assert!(s.default_wpm.is_none() && s.ramp_up && s.text_scale == 1.0);
    assert!(s.watch_folder.is_none() && !s.watching && s.seen.is_empty());
    assert_eq!((SMALLEST_TEXT, LARGEST_TEXT, TEXT_STEP), (0.6, 1.6, 0.1));
}

#[test]
fn every_missing_key_takes_its_default_and_unknown_keys_are_ignored() {
    let root = Folder::new();
    put(r#"{"watching":true,"future":[1,2]}"#, &root.join("settings.json"));
    assert_eq!(Library::new(&root.0).settings(), Settings { watching: true, ..Settings::default() });
    put("{}", &root.join("settings.json"));
    assert_eq!(Library::new(&root.0).settings(), Settings::default());
}

#[test]
fn an_out_of_range_text_scale_clamps() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    put(r#"{"textScale":9}"#, &root.join("settings.json"));
    assert_eq!(library.settings().text_scale, 1.6);
    put(r#"{"textScale":0.1}"#, &root.join("settings.json"));
    assert_eq!(library.settings().text_scale, 0.6);
    let mut s = Settings::default();
    s.set_text_scale(5.0);
    library.save_settings(&s).unwrap();
    assert_eq!(library.settings().text_scale, 1.6);
}

#[test]
fn every_setting_survives_the_file() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    let s = Settings {
        pauses: Pauses::Long,
        cards: Cards::Wait,
        stops_at_chapter_end: true,
        idle_minutes: 30,
        theme: ThemeName::Paper,
        font: ReadingFont::Rounded,
        guides: false,
        key_hints: false,
        word_only: true,
        ..Settings::default()
    };
    library.save_settings(&s).unwrap();
    assert_eq!(library.settings(), s);
    // Each one differs from its default, so a key left out of the reading would show.
    let keys: serde_json::Map<String, serde_json::Value> = serde_json::from_slice(&fs::read(root.join("settings.json")).unwrap()).unwrap();
    assert!(keys.len() >= 13);
}

#[test]
fn a_choice_this_version_doesnt_know_takes_its_default_and_keeps_the_rest() {
    let root = Folder::new();
    put(r#"{"theme":"solar","pauses":7,"cards":"wait","idleMinutes":-5,"watchFolder":"/x","guides":"no"}"#, &root.join("settings.json"));
    let opened = Library::new(&root.0).open_settings();
    assert_eq!(opened.problem, None);
    let s = opened.value;
    assert!(s.theme == ThemeName::Mocha && s.pauses == Pauses::Normal && s.guides);
    assert!(s.cards == Cards::Wait && s.watch_folder.as_deref() == Some("/x") && s.idle_minutes == 0);
}

// The books folder

#[test]
fn the_books_folder_defaults_to_books_in_the_home() {
    let root = Folder::new();
    assert_eq!(Library::new(&root.0).books_folder(), root.join("books"));
}

#[test]
fn a_custom_books_folder_is_read_when_the_library_is_made() {
    let root = Folder::new();
    let custom = root.join("Mes livres é/Tom & Co");
    let mut library = Library::new(&root.0);
    library.set_books_folder(Some(&custom)).unwrap();
    assert_eq!(library.books_folder(), custom);
    assert_eq!(Library::new(&root.0).books_folder(), custom);
    library.set_books_folder(None).unwrap();
    assert_eq!(library.books_folder(), root.join("books"));
    assert_eq!(Library::new(&root.0).books_folder(), root.join("books"));
    assert!(!root.join("library-folder").exists());
}

#[test]
fn the_folder_file_tolerates_newlines_and_blanks() {
    let root = Folder::new();
    put("/tmp/some place/é\n", &root.join("library-folder"));
    assert_eq!(Library::new(&root.0).books_folder(), Path::new("/tmp/some place/é"));
    for blank in ["  \n", ""] {
        put(blank, &root.join("library-folder"));
        assert_eq!(Library::new(&root.0).books_folder(), root.join("books"));
    }
}

// Access

#[test]
fn a_fresh_home_is_ready() {
    let root = Folder::new();
    assert_eq!(Library::new(&root.0).access(), Access::Ready);
    assert_eq!(Library::new(root.join("nothing-here")).access(), Access::Ready);
}

#[test]
fn a_gone_custom_folder_is_missing() {
    let root = Folder::new();
    let mut library = Library::new(&root.0);
    library.set_books_folder(Some(&root.join("gone"))).unwrap();
    assert_eq!(library.access(), Access::Missing);
}

#[test]
fn a_gone_default_folder_is_missing_only_if_there_are_places() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    let mut progress = Progress::default();
    library.save_progress(&progress).unwrap();
    assert_eq!(library.access(), Access::Ready);
    let position = Position::new(0, &chapter("1", &["The first paragraph sets the scene"]), 0);
    progress.places.insert("b".into(), Place { position, fraction: 0.0, updated: 1.0, wpm: None });
    library.save_progress(&progress).unwrap();
    assert_eq!(library.access(), Access::Missing);
    fs::create_dir_all(library.books_folder()).unwrap();
    assert_eq!(library.access(), Access::Ready);
}

#[test]
fn a_folder_that_cannot_be_written_is_read_only_and_still_lists() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    pack("b1", "Book", library.books_folder(), "");
    let mode = |bits| fs::set_permissions(library.books_folder(), fs::Permissions::from_mode(bits)).unwrap();
    mode(0o555);
    let (access, listed) = (library.access(), ids(&library));
    mode(0o755);
    assert_eq!(access, Access::ReadOnly);
    assert_eq!(listed, ["b1"]);
}

// Books

#[test]
fn books_follow_the_folder_and_skip_hidden_and_damaged_packs() {
    let root = Folder::new();
    let mut library = Library::new(&root.0);
    let custom = root.join("elsewhere");
    library.set_books_folder(Some(&custom)).unwrap();
    pack("b2", "Book 10", &custom, "");
    pack("b1", "Book 2", &custom, "");
    pack(".hidden", "Hidden", &custom, "");
    put("{", &custom.join("bad/book.json"));
    put("stray", &custom.join("notes.txt"));
    pack("old", "Elsewhere", &root.join("books"), "");
    let titles: Vec<String> = library.books().into_iter().map(|b| b.title).collect();
    assert_eq!(titles, ["Book 2", "Book 10"]);
}

#[test]
fn a_pack_copied_in_finder_is_not_a_second_book() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    pack("b1", "Book", library.books_folder(), "");
    let copy = library.books_folder().join("b1 copy");
    fs::create_dir(&copy).unwrap();
    fs::copy(library.pack_folder("b1").join("book.json"), copy.join("book.json")).unwrap();
    assert_eq!(ids(&library), ["b1"]);
}

#[test]
fn many_packs_keep_the_title_order() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    for i in 1..=60 {
        pack(&format!("id{i}"), &format!("Title {i}"), library.books_folder(), "");
    }
    let titles: Vec<String> = library.books().into_iter().map(|b| b.title).collect();
    assert_eq!(titles, (1..=60).map(|i| format!("Title {i}")).collect::<Vec<_>>());
}

#[test]
fn the_source_path_is_read_when_there_is_one() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    pack("a", "A", library.books_folder(), r#","source_path":"/Users/k/Books/a.epub""#);
    pack("b", "B", library.books_folder(), "");
    let sources: Vec<Option<String>> = library.books().into_iter().map(|b| b.source).collect();
    assert_eq!(sources, [Some("/Users/k/Books/a.epub".to_string()), None]);
}

#[test]
fn pack_folder_and_cover() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    assert_eq!(library.pack_folder("x"), library.books_folder().join("x"));
    pack("x", "X", library.books_folder(), "");
    assert_eq!(library.cover("x"), None);
    let file = library.pack_folder("x").join("cover.jpg");
    put("jpg", &file);
    assert_eq!(library.cover("x"), Some(file));
}

#[test]
fn chapters_load_from_the_books_folder() {
    let root = Folder::new();
    let mut library = Library::new(&root.0);
    library.set_books_folder(Some(&root.join("elsewhere"))).unwrap();
    pack("x", "X", library.books_folder(), "");
    put(&chapter_json("One"), &library.pack_folder("x").join("chapters/0000.json"));
    let book = &library.books()[0];
    assert_eq!(library.chapter(0, book).unwrap().title, "One");
}

// Places

#[test]
fn a_place_without_wpm_decodes() {
    let json = r#"{"fraction":0.5,"position":{"chapter":3,"chapterTitle":"T","context":["a"],"hash":"h","paragraph":2,"word":1},"updated":1}"#;
    let place: Place = serde_json::from_str(json).unwrap();
    assert_eq!(place.wpm, None);
    let own = Place { wpm: Some(350), ..place };
    let back: Place = serde_json::from_str(&serde_json::to_string(&own).unwrap()).unwrap();
    assert_eq!(back.wpm, Some(350));
}

#[test]
fn start_of_chapter_is_its_first_word_at_the_right_fraction() {
    let root = Folder::new();
    let library = Library::new(&root.0);
    pack("x", "X", library.books_folder(), "");
    put(&chapter_json("One"), &library.pack_folder("x").join("chapters/0000.json"));
    put(&chapter_json("Two"), &library.pack_folder("x").join("chapters/0001.json"));
    let book = &library.books()[0];
    let place = library.start(1, book).unwrap();
    assert_eq!(place.position.chapter, 1);
    assert_eq!(place.position.chapter_title, "Two");
    assert!(place.position.paragraph == 0 && place.position.word == 0);
    assert_eq!(place.fraction, book.fraction(1, 0.0));
    assert_eq!(place.fraction, 0.25);
    assert_eq!(place.wpm, None);
    assert_eq!(library.start(5, book), None);
}
