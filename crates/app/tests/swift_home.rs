//! The Rust half of `scripts/compare-homes`, which runs it on a throwaway home shared with the Swift app. It writes
//! places with the Rust rules, or says what the app's own model opens, or opens each book and saves it again.
//! `ASTERIA_SWIFT_DO` is write, read or resave; `ASTERIA_SWIFT_HOME` the home; `ASTERIA_SWIFT_PLAN` and
//! `ASTERIA_SWIFT_OUT` the places wanted and where the answer goes.

use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::path::PathBuf;
use std::rc::Rc;

use asteria_app::model::Model;
use asteria_core::{BookInfo, Library, Pacing, Place, Position, Progress, Reader, Tag};

fn var(name: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| panic!("{name} isn't set"))
}

fn home() -> PathBuf {
    let home = PathBuf::from(var("ASTERIA_SWIFT_HOME"));
    // It saves over what it finds, so never the real library.
    assert!(!home.to_string_lossy().contains("Application Support"), "not a throwaway home");
    home
}

/// The chapter and word each kind of place means.
fn spot(library: &Library, book: &BookInfo, kind: &str) -> (usize, usize) {
    let tokens = |c: usize| library.chapter(c, book).expect("a chapter").tokens;
    match kind {
        "first" => (0, 0),
        "mid" => {
            let t = tokens(1);
            (1, (t.len() / 2..t.len()).find(|&i| t[i].tag != Tag::Pause).expect("a word"))
        }
        "silent" => {
            let t = tokens(2);
            assert_eq!(t.last().expect("words").tag, Tag::Pause, "the chapter doesn't end in silence");
            (2, t.len() - 1)
        }
        "card" => (0..book.chapters.len())
            .find_map(|c| tokens(c).iter().position(|t| t.tag == Tag::Card).map(|i| (c, i)))
            .expect("a status window"),
        "end" => (book.chapters.len() - 1, tokens(book.chapters.len() - 1).len() - 1),
        other => panic!("no such place {other}"),
    }
}

fn reader(library: &Library, book: &BookInfo, at: &Position, wpm: i64) -> Reader {
    let (from, of) = (library.clone(), book.clone());
    let mut reader = Reader::new(book.clone(), Some(at), wpm, move |i| from.chapter(i, &of).ok().map(Rc::new)).expect("the book opens");
    // With the pacing from the settings, as the app opens a book: it changes how far through a word is.
    let settings = library.settings();
    reader.set_pacing(Pacing { pauses: settings.pauses, cards: settings.cards });
    reader
}

/// The plan is one "book kind speed" line for each place, oldest first. A speed of "-" is a file from v1.1.
fn write(home: PathBuf) {
    let library = Library::new(&home);
    let books = library.books();
    // The choices first: the pacing among them changes how far through each place is.
    let mut s = library.settings();
    s.default_wpm = Some(425);
    s.ramp_up = false;
    s.set_text_scale(1.3);
    s.watch_folder = Some(home.join("watch für me").to_string_lossy().into_owned());
    s.watching = false;
    s.seen = [("a book.epub".to_string(), "12-34".to_string())].into_iter().collect();
    s.pauses = asteria_core::Pauses::Long;
    s.cards = asteria_core::Cards::Wait;
    s.stops_at_chapter_end = true;
    s.idle_minutes = 45;
    s.theme = asteria_core::ThemeName::Everforest;
    s.font = asteria_core::ReadingFont::Rounded;
    s.guides = false;
    s.key_hints = false;
    s.word_only = true;
    library.save_settings(&s).expect("settings saved");
    let mut places = BTreeMap::new();
    for (i, line) in std::fs::read_to_string(var("ASTERIA_SWIFT_PLAN")).expect("a plan").lines().enumerate() {
        let part: Vec<&str> = line.split('\t').collect();
        let book = books.iter().find(|b| b.id == part[0]).expect("the book is there");
        let (chapter, token) = spot(&library, book, part[1]);
        let position = Position::new(chapter, &library.chapter(chapter, book).expect("a chapter"), token);
        let wpm = part[2].parse::<i64>().ok();
        let fraction = reader(&library, book, &position, wpm.unwrap_or(350)).book_fraction();
        places.insert(book.id.clone(), Place { position, fraction, updated: 800_000_000.0 + i as f64, wpm });
    }
    library.save_progress(&Progress { wpm: 350, minimap_hidden: Some(true), places }).expect("places saved");
}

/// What the app shows of this home: its choices, its grid in order, and the word each book opens at.
fn read(home: PathBuf) -> String {
    let mut model = Model::new(Library::new(home));
    let mut out = String::new();
    if let Some(problem) = &model.problem {
        writeln!(out, "problem {problem}").unwrap();
    }
    let s = model.settings();
    let low = |v: &dyn std::fmt::Debug| format!("{v:?}").to_lowercase();
    writeln!(out, "defaultWpm {:?}\nrampUp {}\ntextScale {:.2}\nwatchFolder {}\nwatching {}", s.default_wpm.unwrap_or(0), s.ramp_up,
        s.text_scale, s.watch_folder.as_deref().unwrap_or("-"), s.watching).unwrap();
    for (name, stamp) in &s.seen {
        writeln!(out, "seen {name} {stamp}").unwrap();
    }
    writeln!(out, "pauses {}\ncards {}\nstopsAtChapterEnd {}\nidleMinutes {}", low(&s.pauses), low(&s.cards), s.stops_at_chapter_end, s.idle_minutes).unwrap();
    writeln!(out, "theme {}\nfont {}\nguides {}\nkeyHints {}\nwordOnly {}", low(&s.theme), low(&s.font), s.guides, s.key_hints, s.word_only).unwrap();
    writeln!(out, "wpm {}\nminimap {}", model.progress.wpm, model.minimap_visible).unwrap();
    for book in model.books.clone() {
        let Some(place) = model.progress.places.get(&book.id).cloned() else {
            writeln!(out, "new {}", book.id).unwrap();
            continue;
        };
        model.open(book.clone());
        let r = model.reader.as_ref().expect("the book opens");
        writeln!(out, "book {} chapter {} token {} {} wpm {} at {:.9} shelf {:.9} word {:?}", book.id, r.chapter_index(), r.index(),
            format!("{:?}", r.token().tag).to_lowercase(), r.wpm(), r.book_fraction(), place.fraction, r.token().text).unwrap();
    }
    out
}

/// As the app would if each book were opened and shut again, oldest first so the grid keeps its order.
fn resave(home: PathBuf) {
    let mut model = Model::new(Library::new(home));
    let mut books = model.books.clone();
    books.retain(|b| model.progress.places.contains_key(&b.id));
    books.reverse();
    for book in books {
        model.open(book);
        model.save(0.0);
        // Two saves within a clock tick would tie.
        std::thread::sleep(std::time::Duration::from_millis(5));
    }
    model.library.save_settings(model.settings()).expect("settings saved");
}

#[test]
#[ignore = "run by scripts/compare-homes"]
fn shared_home() {
    match var("ASTERIA_SWIFT_DO").as_str() {
        "write" => write(home()),
        "read" => std::fs::write(var("ASTERIA_SWIFT_OUT"), read(home())).expect("the answer is written"),
        "resave" => resave(home()),
        other => panic!("can't {other}"),
    }
}
