mod common;
use asteria_core::{Cards, Chapter, Pacing, Paragraph, Pauses, Reader, Stop, Tag, Token};
use common::*;

/// A chapter from tokens as the importer writes them, one paragraph.
fn one(tokens: Vec<Token>) -> Chapter {
    Chapter::new("C".into(), vec![Paragraph { start: 0, hash: "h".into() }], tokens)
}

fn word(text: &str, weight: f64) -> Token {
    Token { weight, ..Token::word(text) }
}

fn pause(weight: f64) -> Token {
    Token { tag: Tag::Pause, weight, ..Token::default() }
}

fn pauses(pauses: Pauses) -> Pacing {
    Pacing { pauses, ..Pacing::default() }
}

fn cards(cards: Cards) -> Pacing {
    Pacing { cards, ..Pacing::default() }
}

fn weights(c: &Chapter, pacing: Pacing) -> Vec<f64> {
    c.paced(pacing).tokens.iter().map(|t| t.weight).collect()
}

/// Runs the clock until something stops it or the time is up. Returns when it ended.
fn run(r: &mut Reader, from: f64, seconds: f64, mut done: impl FnMut(&mut Reader) -> bool) -> f64 {
    let mut now = from;
    while now < from + seconds && r.playing() && !done(r) {
        now += 1.0 / 60.0;
        r.tick(now, 1.0 / 60.0);
    }
    now
}

fn long_chapter(title: &str) -> Chapter {
    let paras: Vec<String> = (0..40).map(|i| format!("one two three | four five {i}")).collect();
    chapter(title, &paras.iter().map(String::as_str).collect::<Vec<_>>())
}

// Pauses

#[test]
fn normal_pacing_changes_no_word() {
    let c = one(vec![word("Remarkable,", 2.25), word("end.", 2.8), pause(6.0)]);
    assert_eq!(c.paced(Pacing::default()).tokens, c.tokens);
}

#[test]
fn pauses_stretch_and_shrink_but_plain_words_dont() {
    // Ten letters is 1.5 for length, and a comma 1.5 on top.
    let c = one(vec![word("Remarkable,", 2.25), word("Remarkable", 1.5), word("end.", 2.8)]);
    for (got, want) in weights(&c, pauses(Pauses::Long)).iter().zip([1.5 * 1.75, 1.5, 3.7]) {
        assert!(near(*got, want));
    }
    for (got, want) in weights(&c, pauses(Pauses::Short)).iter().zip([1.5 * 1.25, 1.5, 1.9]) {
        assert!(near(*got, want));
    }
}

#[test]
fn a_word_never_gets_less_than_its_plain_time() {
    // Glitch text can weigh less than its letters say.
    let c = one(vec![word("Remarkable", 1.0)]);
    for choice in Pauses::ALL {
        assert_eq!(weights(&c, pauses(choice)), [1.0]);
    }
}

#[test]
fn status_windows_stay_up_longer_or_shorter() {
    let c = one(vec![Token { tag: Tag::Card, ..word("[Status]", 20.0) }]);
    assert_eq!(weights(&c, cards(Cards::Longer)), [30.0]);
    assert!(near(weights(&c, cards(Cards::Shorter))[0], 14.0));
    assert_eq!(weights(&c, cards(Cards::Wait)), [20.0]);
}

#[test]
fn a_scene_break_is_long_enough_to_notice() {
    let c = one(vec![word("a", 1.0), pause(2.0), word("b", 1.0), pause(6.0)]);
    assert_eq!(weights(&c, Pacing::default()), [1.0, 5.0, 1.0, 6.0]);
}

#[test]
fn pacing_applies_to_the_open_book_and_to_time_left() {
    let c = one(vec![word("a,", 1.5), word("b,", 1.5), word("c", 1.0)]);
    let mut r = reader_at(&[c.clone(), c], None, 120);
    assert!(near(r.seconds_left_in_chapter(), 2.0));
    r.set_pacing(pauses(Pauses::Long));
    assert!(near(r.seconds_left_in_chapter(), 2.25));
    r.go_to_chapter(1);
    assert!(near(r.seconds_left_in_chapter(), 2.25));
    r.set_pacing(Pacing::default());
    assert!(near(r.seconds_left_in_chapter(), 2.0));
}

// Status windows

#[test]
fn a_status_window_can_wait_for_space() {
    let mut r = reader(&[chapter_with("C", &["[Status]", "after the card"], &[0])]);
    r.set_pacing(cards(Cards::Wait));
    r.play(0.0);
    run(&mut r, 0.0, 60.0, |_| false);
    assert!(r.index() == 0 && r.playing() && r.waiting());
    assert_eq!(r.card_remaining(60.0).0, 1.0);
    r.space_down(60.1);
    r.space_up(60.2);
    assert!(r.index() == 1 && r.playing() && !r.waiting());
}

#[test]
fn a_long_press_on_a_waiting_window_keeps_it() {
    let mut r = reader(&[chapter_with("C", &["[Status]", "after the card"], &[0])]);
    r.set_pacing(cards(Cards::Wait));
    r.play(0.0);
    r.space_down(1.0);
    r.space_up(3.0);
    run(&mut r, 3.0, 20.0, |_| false);
    assert!(r.index() == 0 && r.waiting());
}

#[test]
fn words_start_slowly_after_a_status_window() {
    let mut r = reader(&[chapter_with("C", &["one two three four five six", "[Status]", "after the card"], &[1])]);
    r.play(0.0);
    let shown = run(&mut r, 0.0, 60.0, |r| r.token().text == "after");
    assert!(r.ramp(shown) > 1.5);
}

// Stopping

#[test]
fn reading_can_stop_between_chapters() {
    let mut r = reader(&[chapter("A", &["one two"]), chapter("B", &["three four"])]);
    r.stops_at_chapter_end = true;
    r.play(0.0);
    let end = run(&mut r, 0.0, 60.0, |_| false);
    assert!(!r.playing() && r.chapter_index() == 1 && r.index() == 0);
    assert_eq!(r.stop(), Some(Stop::ChapterEnd));
    r.play(end + 60.0);
    assert!(r.playing() && r.stop().is_none());
}

#[test]
fn a_plain_pause_is_no_stop() {
    let mut r = reader(&[long()]);
    r.play(0.0);
    r.tick(0.1, 0.0);
    r.pause();
    assert_eq!(r.stop(), None);
}

#[test]
fn no_key_for_a_long_time_stops_at_the_chapter_end() {
    let mut r = reader(&[long_chapter("A"), long_chapter("B"), long_chapter("C")]);
    r.idle_seconds = Some(30.0);
    r.touched(0.0);
    r.play(0.0);
    let end = run(&mut r, 0.0, 600.0, |_| false);
    assert!(!r.playing() && r.stop() == Some(Stop::Idle) && r.index() == 0);
    assert_eq!(r.chapter_index(), 1, "chapter A alone lasts over 30 s");
    // And there's a way back to the last place someone was there.
    assert!(r.can_go_back());
    r.go_back();
    assert!(r.chapter_index() == 0 && r.index() == 0 && !r.playing());
    assert!(end > 30.0);
}

#[test]
fn nodding_off_after_a_chapter_jump_goes_back_to_the_new_chapter() {
    let mut r = reader(&[long_chapter("A"), long_chapter("B"), long_chapter("C")]);
    r.idle_seconds = Some(30.0);
    r.play(0.0);
    // The key that jumps is the last one pressed.
    r.touched(1.0);
    r.jump_chapter(1, 1.0);
    run(&mut r, 1.0, 600.0, |_| false);
    assert!(r.stop() == Some(Stop::Idle) && r.chapter_index() == 2);
    r.go_back();
    assert!(r.chapter_index() == 1 && r.index() == 0, "not the chapter you left");
}

#[test]
fn a_key_press_starts_the_nod_off_clock_again() {
    let mut r = reader(&[long_chapter("A"), long_chapter("B")]);
    r.idle_seconds = Some(60.0);
    r.touched(0.0);
    r.play(0.0);
    run(&mut r, 0.0, 600.0, |r| {
        // Someone's there all along.
        r.touched(r.index() as f64);
        r.chapter_index() == 1
    });
    assert!(r.playing() && r.chapter_index() == 1);
}

// The way back

#[test]
fn a_stray_chapter_jump_can_be_undone_to_the_word() {
    let mut r = reader(&[long_chapter("A"), long_chapter("B"), long_chapter("C")]);
    assert!(!r.can_go_back());
    r.jump(37);
    r.play(0.0);
    r.pause();
    let at = r.index();
    r.jump_chapter(1, 1.0);
    r.jump_chapter(1, 2.0);
    assert!(r.chapter_index() == 2 && r.can_go_back());
    r.go_back();
    assert!(r.chapter_index() == 0 && r.index() == at && !r.playing());
    // Once more returns to where you'd gone.
    r.go_back();
    assert!(r.chapter_index() == 2 && r.index() == 0);
}

#[test]
fn the_way_back_is_to_where_you_last_read() {
    let mut r = reader(&[long_chapter("A"), long_chapter("B")]);
    r.jump(20);
    r.play(0.0);
    r.pause();
    r.go_to_chapter(1);
    r.jump(50);
    r.jump(60);
    r.go_back();
    assert!(r.chapter_index() == 0 && r.index() == 20);
}

#[test]
fn a_jump_while_reading_can_be_undone_too() {
    let mut r = reader(&[long_chapter("A"), long_chapter("B")]);
    r.play(0.0);
    let now = run(&mut r, 0.0, 5.0, |_| false);
    let at = r.index();
    r.jump_chapter(1, now);
    r.go_back();
    assert!(r.chapter_index() == 0 && r.index() == at && !r.playing());
}

// The whole book

#[test]
fn time_left_in_the_book_adds_the_chapters_to_come() {
    let c = one(vec![word("a", 1.0), word("b", 1.0), word("c", 1.0)]);
    let mut r = reader_at(&[c.clone(), c.clone(), c], None, 120);
    assert!(near(r.seconds_left_in_book(), 4.5));
    r.go_to_chapter(2);
    assert!(near(r.seconds_left_in_book(), 1.5));
}
