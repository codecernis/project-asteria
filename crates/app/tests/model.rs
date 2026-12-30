//! What keys, frames and clicks do, as `--selftest keys`, `chapters`, `safety` and `premium` hold the Swift app to.

mod common;
use asteria_app::key::Key;
use asteria_app::model::{Changed, Effect, Model, Screen};
use asteria_core::{Library, Tag};
use common::*;

const FRAME: f64 = 1.0 / 120.0;

fn open(books: &[usize]) -> (Home, Model) {
    let home = Home::with(books);
    let mut m = home.model();
    m.change(|s| s.ramp_up = false);
    m.key_down(Key::Enter, false, 0.0);
    assert_eq!(m.screen, Screen::Reader);
    (home, m)
}

fn tap(m: &mut Model, key: Key, now: f64) {
    m.key_down(key, false, now);
    m.key_up(key, now + 0.05);
}

fn at(m: &Model) -> usize {
    m.reader.as_ref().unwrap().index()
}

/// Frames from one time to another; how many words went by.
fn run(m: &mut Model, from: f64, to: f64) -> usize {
    let mut words = 0;
    let mut t = from;
    while t < to {
        if m.frame(t, FRAME) == Changed::Word {
            words += 1;
        }
        t += FRAME;
    }
    words
}

fn saved(home: &Home) -> asteria_core::Progress {
    Library::new(&home.0).load_progress()
}

#[test]
fn space_reads_and_holding_it_is_half_speed() {
    let (_home, mut m) = open(&[2]);
    tap(&mut m, Key::Space, 1.0);
    assert!(m.playing() && m.stays_awake());
    assert_eq!(m.effects.iter().filter(|e| **e == Effect::HidePointer).count(), 1);
    // 300 words a minute is five a second.
    let words = run(&mut m, 1.1, 5.1);
    assert!((19..=21).contains(&words), "{words}");
    m.key_down(Key::Space, false, 5.1);
    run(&mut m, 5.1, 5.5);
    assert!(m.reader.as_ref().unwrap().slowed());
    m.key_up(Key::Space, 5.6);
    assert!(m.playing() && !m.reader.as_ref().unwrap().slowed());
    tap(&mut m, Key::Space, 6.0);
    assert!(!m.playing() && !m.stays_awake());
}

#[test]
fn a_held_space_is_one_press() {
    let (_home, mut m) = open(&[1]);
    m.key_down(Key::Space, false, 1.0);
    for i in 0..10 {
        assert!(m.key_down(Key::Space, true, 1.1 + f64::from(i) * 0.03));
    }
    m.key_up(Key::Space, 1.2);
    assert!(m.playing());
}

#[test]
fn speed_and_size_keys() {
    let (home, mut m) = open(&[1]);
    m.key_down(Key::Right, false, 1.0);
    m.key_down(Key::Right, true, 1.1);
    assert_eq!(m.reader.as_ref().unwrap().wpm(), 350);
    assert!(m.speed_changed());
    m.wake(m.due().unwrap());
    assert!(!m.speed_changed() && m.due().is_none());
    for _ in 0..20 {
        m.key_down(Key::Up, true, 2.0);
    }
    assert_eq!(m.settings().text_scale, 1.6);
    for _ in 0..4 {
        m.key_down(Key::Down, true, 2.0);
    }
    assert_eq!(m.settings().text_scale, 1.2);
    assert_eq!(Library::new(&home.0).settings().text_scale, 1.2);
}

#[test]
fn a_held_j_saves_when_its_let_go() {
    let (home, mut m) = open(&[1]);
    m.key_down(Key::WordForward, false, 1.0);
    let before = saved(&home).places["a"].position.clone();
    for _ in 0..5 {
        m.key_down(Key::WordForward, true, 1.1);
    }
    assert_eq!(saved(&home).places["a"].position, before);
    m.key_up(Key::WordForward, 1.3);
    assert_eq!(saved(&home).places["a"].position.word, 6);
    m.key_down(Key::WordBack, false, 1.4);
    assert_eq!(at(&m), 5);
}

#[test]
fn m_tapped_hides_the_map_and_held_shows_the_page() {
    let (home, mut m) = open(&[1]);
    assert!(m.minimap_visible);
    tap(&mut m, Key::Minimap, 1.0);
    assert!(!m.minimap_visible && m.zoom.is_none());
    assert_eq!(saved(&home).minimap_hidden, Some(true));
    assert!(!home.model().minimap_visible);

    tap(&mut m, Key::Space, 2.0);
    m.key_down(Key::Minimap, false, 3.0);
    m.wake(3.2);
    assert!(m.zoom.is_none());
    m.wake(3.25);
    assert!(m.zoom.is_some() && !m.playing());
    // Nothing else means anything while it's up.
    assert!(m.key_down(Key::Right, false, 3.3));
    assert_eq!(m.reader.as_ref().unwrap().wpm(), 300);
    m.key_up(Key::Minimap, 4.0);
    assert!(m.zoom.is_none() && m.playing() && !m.minimap_visible);
}

#[test]
fn a_word_clicked_on_the_page_stays_there_paused() {
    let (home, mut m) = open(&[1]);
    tap(&mut m, Key::Space, 1.0);
    m.key_down(Key::Minimap, false, 2.0);
    m.wake(2.3);
    m.zoom_pick(33, 2.5);
    m.key_up(Key::Minimap, 3.0);
    assert!(!m.playing() && at(&m) == 33);
    assert_eq!(saved(&home).places["a"].position.word, 13);
}

#[test]
fn a_held_escape_closes_one_thing() {
    let (_home, mut m) = open(&[3]);
    tap(&mut m, Key::Chapters, 1.0);
    m.key_down(Key::Escape, false, 2.0);
    m.key_down(Key::Escape, true, 2.1);
    assert!(m.chapter_list.is_none() && m.screen == Screen::Reader);
    m.key_down(Key::Escape, false, 3.0);
    assert_eq!(m.screen, Screen::Library);
}

#[test]
fn the_chapter_list_searches_and_goes() {
    let (_home, mut m) = open(&[14]);
    m.key_down(Key::Chapters, false, 1.0);
    // Still held: not the start of a search. After that, t is a letter.
    assert!(m.key_down(Key::Chapters, true, 1.1));
    m.search_chapters("12");
    assert!(!m.key_down(Key::Chapters, false, 1.2));
    assert_eq!(m.chapter_list.as_ref().unwrap().matches[0], 11);
    m.key_down(Key::Enter, false, 2.0);
    assert_eq!((m.reader.as_ref().unwrap().chapter_index(), at(&m)), (11, 0));
    assert!(m.effects.contains(&Effect::LeaveSearch) && !m.playing());
    // The same chapter again keeps the word.
    m.key_down(Key::WordForward, false, 3.0);
    m.key_down(Key::Chapters, false, 3.1);
    assert_eq!(m.chapter_list.as_ref().unwrap().selected, 11);
    m.key_down(Key::Enter, false, 3.2);
    assert_eq!(at(&m), 1);
    // A search with nothing in it.
    m.key_down(Key::Chapters, false, 4.0);
    m.search_chapters("zebra");
    for key in [Key::Down, Key::Up, Key::Enter] {
        m.key_down(key, false, 4.1);
    }
    assert!(m.chapter_list.is_some());
}

#[test]
fn losing_focus_pauses_ends_holds_and_saves() {
    let (home, mut m) = open(&[1]);
    tap(&mut m, Key::Space, 1.0);
    run(&mut m, 1.1, 3.0);
    m.key_down(Key::Minimap, false, 3.0);
    m.focus_lost(3.1);
    assert!(!m.playing() && m.due().is_none());
    assert_eq!(saved(&home).places["a"].position.word as usize, at(&m));
}

#[test]
fn the_place_is_saved_every_five_seconds_while_reading() {
    let (home, mut m) = open(&[1]);
    m.change(|s| s.idle_minutes = 0);
    tap(&mut m, Key::Space, 1.0);
    run(&mut m, 1.1, 9.0);
    let there = saved(&home).places["a"].position.clone();
    let word = there.paragraph as usize * 20 + there.word as usize;
    assert!(at(&m) - word <= 25, "{word} of {}", at(&m));
}

#[test]
fn a_chapter_that_cant_be_read_says_so() {
    let (home, mut m) = open(&[3]);
    std::fs::write(chapter_file(&home.0.join("books/a"), 2), "damaged").unwrap();
    m.key_down(Key::NextChapter, false, 1.0);
    assert!(m.problem.is_none());
    m.key_down(Key::NextChapter, false, 2.0);
    assert!(m.problem.as_ref().unwrap().contains("Couldn't read that chapter"));
    // Read into it instead.
    m.problem = None;
    tap(&mut m, Key::Space, 3.0);
    run(&mut m, 3.1, 30.0);
    assert!(!m.playing() && m.problem.is_some());
    // The library puts the message away once it's listed again.
    m.key_down(Key::Escape, false, 31.0);
    assert!(m.problem.is_none());
}

#[test]
fn a_book_that_cant_be_opened_stays_in_the_library() {
    let home = Home::with(&[1]);
    let mut m = home.model();
    std::fs::remove_dir_all(home.0.join("books/a/chapters")).unwrap();
    m.key_down(Key::Enter, false, 0.0);
    assert_eq!((m.screen, m.problem.as_deref()), (Screen::Library, Some("Couldn't open Book a. Import it again.")));
}

#[test]
fn closing_puts_the_book_first_and_picks_it() {
    let home = Home::with(&[1, 1, 1]);
    let mut m = home.model();
    m.key_down(Key::Right, false, 0.0);
    m.key_down(Key::Right, false, 0.0);
    m.key_down(Key::Enter, false, 0.0);
    m.key_down(Key::Escape, false, 1.0);
    assert_eq!((m.books[0].id.as_str(), m.selected), ("c", 0));
}

#[test]
fn arrows_move_over_the_grid() {
    let home = Home::with(&[1; 8]);
    let mut m = home.model();
    m.columns = 3;
    let mut go = |key| {
        m.key_down(key, false, 0.0);
        (m.selected, m.ring_glides)
    };
    assert_eq!(go(Key::Left), (0, true));
    assert_eq!(go(Key::Right), (1, true));
    assert_eq!(go(Key::Right), (2, true));
    // To the start of the next row is no slide.
    assert_eq!(go(Key::Right), (3, false));
    assert_eq!(go(Key::Up), (0, true));
    assert_eq!(go(Key::Up), (0, true));
    go(Key::Right);
    go(Key::Right);
    assert_eq!(go(Key::Down), (5, true));
    // A short last row is still reached from above.
    assert_eq!(go(Key::Down), (7, true));
    assert_eq!(go(Key::Down), (7, true));
    assert!(!m.key_down(Key::Skip, false, 0.0));
    m.sheet_is_up = true;
    assert!(!m.key_down(Key::Left, false, 0.0));
}

#[test]
fn a_replaced_book_goes_on_from_the_readers_own_place() {
    let (home, mut m) = open(&[2]);
    tap(&mut m, Key::Space, 1.0);
    run(&mut m, 1.1, 4.0);
    let was = at(&m);
    pack(&home.0.join("books"), "a", "Book a", 3);
    m.imported("a", 4.0);
    assert!(m.playing() && at(&m) == was);
    assert_eq!(m.reader.as_ref().unwrap().book().chapters.len(), 3);
    // Some other book landing doesn't disturb this one.
    pack(&home.0.join("books"), "z", "Book z", 1);
    m.imported("z", 4.1);
    assert_eq!(m.books.len(), 1);
}

#[test]
fn resets_and_folders() {
    let (home, mut m) = open(&[3]);
    m.key_down(Key::NextChapter, false, 1.0);
    m.key_down(Key::Skip, false, 1.0);
    m.key_down(Key::Escape, false, 2.0);
    let book = m.books[0].clone();
    let read = m.progress.places["a"].updated;
    m.reset_chapter(&book);
    let place = &m.progress.places["a"];
    assert_eq!((place.position.chapter, place.position.word, place.updated), (1, 0, read));
    m.reset_book(&book);
    assert_eq!(m.fraction(&book), 0.0);
    // Another library folder, then back to the default by picking it by hand.
    let other = home.0.join("other");
    pack(&other, "q", "Q", 1);
    m.use_library_folder(Some(&other));
    assert_eq!(m.books[0].id, "q");
    m.use_library_folder(Some(&home.0.join("books")));
    assert_eq!((m.books[0].id.as_str(), m.library.books_folder()), ("a", home.0.join("books").as_path()));
    assert!(!home.0.join("location.json").exists() || Library::new(&home.0).books_folder() == home.0.join("books"));
    // The library can't be watched for new books.
    m.use_watched_folder(&home.0.join("books"), true);
    assert!(m.watch_problem.is_some() && !m.settings().watching);
    assert!(m.set_watching(true));
    m.use_watched_folder(&other, true);
    assert!(m.settings().watching && m.effects.contains(&Effect::Watch));
}

#[test]
fn deleting_the_open_book_closes_it() {
    let (home, mut m) = open(&[1, 1]);
    assert_eq!(m.target_book().unwrap().id, "a");
    assert_eq!(m.leave_book("a"), home.0.join("books/a"));
    assert_eq!(m.screen, Screen::Library);
    assert_eq!(m.target_book().unwrap().id, m.books[0].id);
}

#[test]
fn random_keys_never_break_it() {
    use Key::*;
    let all = [Space, Left, Right, Up, Down, PreviousChapter, NextChapter, WordBack, WordForward, Rewind, Skip, Chapters, Minimap, Back, Escape, Enter];
    let (home, mut m) = open(&[3, 2]);
    let (mut seed, mut now) = (7u64, 1.0);
    for _ in 0..20_000 {
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        let key = all[(seed >> 33) as usize % all.len()];
        let repeat = seed >> 60 == 0;
        m.key_down(key, repeat, now);
        now += (seed >> 40 & 0xFF) as f64 / 500.0;
        if seed >> 50 & 3 != 0 {
            m.key_up(key, now);
        }
        m.wake(now);
        m.frame(now, FRAME);
        m.effects.clear();
        if m.screen == Screen::Library {
            m.key_down(Enter, false, now);
        }
        assert_eq!(m.problem, None);
    }
    m.save(now);
    // Where it was is where it opens.
    let reader = m.reader.as_ref().unwrap();
    let mut again = home.model();
    again.open(reader.book().clone());
    let back = again.reader.as_ref().unwrap();
    let silent = |r: &asteria_core::Reader| r.token().tag == Tag::Pause;
    assert_eq!(back.chapter_index(), reader.chapter_index());
    assert!(back.index() == reader.index() || silent(reader));
}
