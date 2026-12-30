mod common;
use asteria_core::reader::{HOLD_SECONDS, RAMP_SECONDS, STEP};
use asteria_core::{Chapter, Paragraph, Position, Reader, Tag, Token};
use common::*;

#[test]
fn two_minutes_do_not_drift() {
    let long = long();
    for wpm in [300, 600] {
        for hz in [60.0, 120.0, 59.94] {
            let mut r = reader_at(std::slice::from_ref(&long), None, wpm);
            r.play(0.0);
            // Skip the ramp so the plain formula applies.
            let mut now = 0.0;
            while now < RAMP_SECONDS + 1.0 {
                now += 1.0 / hz;
                r.tick(now, 1.0 / hz);
            }
            while !r.tick(now, 1.0 / hz) {
                now += 1.0 / hz;
            }
            let (began, from) = (now, r.index());
            let (mut worst, mut expected) = (0.0f64, 0.0);
            while now - began < 120.0 {
                now += 1.0 / hz;
                let before = r.index();
                if r.tick(now, 1.0 / hz) {
                    assert_eq!(r.index(), before + 1, "a word was skipped");
                    expected += long.tokens[before].weight * 60.0 / wpm as f64;
                    worst = worst.max((now - began - expected).abs());
                }
            }
            let measured = now - began;
            assert!(r.index() - from > 200);
            assert!(worst < 1.01 / hz + 1e-6, "every word lands within a frame of the formula, not just the last");
            assert!((measured - expected).abs() / measured < 0.01);
        }
    }
}

#[test]
fn a_stall_does_not_race_through_words() {
    let mut r = reader(&[long()]);
    r.play(0.0);
    r.tick(0.1, 0.0);
    let before = r.index();
    r.tick(3600.0, 0.0);
    assert_eq!(r.index(), before + 1);
    r.tick(3600.01, 0.0);
    assert_eq!(r.index(), before + 1);
}

#[test]
fn ramp_starts_slow_and_ends_at_full_speed() {
    let mut r = reader(&[long()]);
    r.play(10.0);
    assert!(near(r.ramp(10.0), 1.6));
    assert!(r.ramp(11.0) < 1.6 && r.ramp(11.0) > 1.0);
    assert!(r.ramp(12.0) == 1.0 && r.ramp(50.0) == 1.0);
    assert!(near(r.deadline(), 10.0 + 0.2 * 1.6));
}

#[test]
fn space_toggles_and_speed_steps() {
    let mut r = reader(&[long()]);
    r.space_down(0.0);
    r.space_up(0.1);
    assert!(r.playing());
    r.change_speed(STEP, 0.1);
    assert_eq!(r.wpm(), 325);
    r.space_down(1.0);
    r.space_up(1.1);
    assert!(!r.playing());
    r.change_speed(-5000, 1.0);
    assert_eq!(r.wpm(), 100);
    r.change_speed(5000, 1.0);
    assert_eq!(r.wpm(), 1000);
}

#[test]
fn speed_change_rescales_the_word_on_screen() {
    let mut r = reader(&[long()]);
    r.play(0.0);
    let left = r.deadline() - 0.1;
    r.change_speed(300, 0.1);
    assert!(near(r.deadline() - 0.1, left / 2.0));
}

#[test]
fn rewind_goes_to_sentence_start_then_back() {
    let c0 = chapter("Zero", &["first one here now", "last line of zero | final words"]);
    let c1 = chapter("One", &["alpha beta gamma delta epsilon | zeta eta theta iota kappa"]);
    let at = Position::new(1, &c1, 9);
    let mut r = reader_at(&[c0, c1], Some(&at), 300);
    r.rewind(0.0);
    assert_eq!(r.token().text, "zeta");
    r.rewind(0.0);
    assert_eq!(r.token().text, "alpha");
    r.rewind(0.0);
    assert_eq!((r.chapter_index(), r.token().text.as_str()), (0, "final"));
    for _ in 0..5 {
        r.rewind(0.0);
    }
    assert_eq!((r.chapter_index(), r.index()), (0, 0));
}

#[test]
fn chapters_jump_and_clamp() {
    let mut r = reader(&[chapter("A", &["a a a"]), chapter("B", &["b b b"])]);
    r.jump_chapter(1, 0.0);
    assert_eq!((r.chapter_index(), r.index()), (1, 0));
    r.jump_chapter(1, 0.0);
    assert_eq!(r.chapter_index(), 1);
    r.jump_chapter(-1, 0.0);
    r.jump_chapter(-1, 0.0);
    assert_eq!((r.chapter_index(), r.index()), (0, 0));
}

#[test]
fn reads_on_into_the_next_chapter_and_stops_at_the_end() {
    let mut r = reader(&[chapter("A", &["a a"]), chapter("B", &["b b"])]);
    r.play(0.0);
    let mut now = 0.0;
    while r.playing() && now < 60.0 {
        now += 1.0 / 60.0;
        r.tick(now, 1.0 / 60.0);
    }
    assert!(r.at_end() && !r.playing() && r.book_fraction() == 1.0);
    r.play(now);
    assert!(!r.playing());
}

fn on_card() -> Reader {
    let mut r = reader(&[chapter_with("C", &["go", "Name: Kim\nAge: 28", "after words"], &[1])]);
    r.play(0.0);
    r.tick(r.deadline(), 0.0);
    assert_eq!(r.token().tag, Tag::Card);
    r
}

#[test]
fn card_moves_on_by_itself() {
    let mut r = on_card();
    let end = r.deadline();
    assert!(near(r.card_remaining(end - 1.0).1, 1.0));
    r.tick(end - 0.01, 0.0);
    assert_eq!(r.token().tag, Tag::Card);
    r.tick(end, 0.0);
    assert_eq!(r.token().text, "after");
}

#[test]
fn tapping_space_skips_a_card() {
    let mut r = on_card();
    r.space_down(1.0);
    r.space_up(1.1);
    assert!(r.token().text == "after" && r.playing());
}

#[test]
fn holding_space_keeps_a_card_open() {
    let mut r = on_card();
    let now = r.deadline() - 1.0;
    r.space_down(now);
    r.space_down(now + 0.2); // key repeat
    r.tick(now + 30.0, 0.0);
    assert!(r.token().tag == Tag::Card && r.holding());
    r.space_up(now + 30.0);
    r.tick(now + 30.9, 0.0);
    assert_eq!(r.token().tag, Tag::Card);
    r.tick(now + 31.0, 0.0);
    assert_eq!(r.token().text, "after");
}

#[test]
fn time_left_counts_down() {
    let long = long();
    let mut r = reader(std::slice::from_ref(&long));
    let all = r.seconds_left_in_chapter();
    assert!((all - long.tokens.iter().map(|t| t.weight).sum::<f64>() * 0.2).abs() < 1e-6);
    r.play(0.0);
    r.tick(r.deadline(), 0.0);
    assert!(r.seconds_left_in_chapter() < all);
}

/// The place and length of the anchor letter as Core Text counts, to compare with the Swift test.
#[test]
fn anchor_range_counts_scalars_not_characters() {
    let utf16 = |text: &str, anchor| {
        let range = Token { anchor, ..Token::word(text) }.anchor_range();
        let count = |s: &str| s.encode_utf16().count();
        (count(&text[..range.start]), count(&text[range]))
    };
    assert_eq!(utf16("“Hello", 2), (2, 1));
    assert_eq!(utf16("👍yes", 2), (3, 1));
    assert_eq!(utf16("", 4).1, 0);
}

// Stepping

#[test]
fn stepping_pauses_and_moves_one_word() {
    let mut r = reader(&[long()]);
    r.play(0.0);
    r.step(1);
    assert!(!r.playing() && r.index() == 1);
    r.step(-1);
    assert_eq!(r.index(), 0);
}

#[test]
fn stepping_stops_at_chapter_edges() {
    let mut r = reader(&[chapter("A", &["one two three"]), chapter("B", &["x y"])]);
    r.step(-1);
    assert_eq!((r.chapter_index(), r.index()), (0, 0));
    r.jump(2);
    for _ in 0..5 {
        r.step(1);
    }
    assert!(r.chapter_index() == 0 && r.token().text == "three");
}

#[test]
fn stepping_skips_blank_pauses() {
    let pause = || Token { tag: Tag::Pause, weight: 6.0, ..Token::default() };
    let c = Chapter::new(
        "P".into(),
        vec![Paragraph { start: 0, hash: "p".into() }],
        vec![Token::word("a"), pause(), Token::word("b"), pause()],
    );
    let mut r = reader(&[c]);
    r.step(1);
    assert_eq!(r.token().text, "b");
    r.step(-1);
    assert_eq!(r.token().text, "a");
}

#[test]
fn stepping_onto_a_card_shows_it_paused() {
    let mut r = reader(&[chapter_with("C", &["go", "Name: Kim", "after words"], &[1])]);
    r.play(0.0);
    r.step(1);
    assert!(r.token().tag == Tag::Card && !r.playing());
    r.step(1);
    assert_eq!(r.token().text, "after");
}

#[test]
fn stepping_ends_a_card_hold() {
    let mut r = on_card();
    r.space_down(r.deadline() - 1.0);
    assert!(r.holding());
    r.step(1);
    assert!(!r.holding() && !r.playing());
}

#[test]
fn jump_clamps_and_avoids_pauses() {
    let c = chapter("J", &["a b | c d"]);
    let count = c.tokens.len();
    let mut r = reader(&[c]);
    r.play(0.0);
    r.jump(-5);
    assert!(r.index() == 0 && !r.playing());
    r.jump(9999);
    assert_eq!(r.index(), count - 2);
    assert_ne!(r.token().tag, Tag::Pause);
    r.jump(count as isize - 1);
    assert_eq!(r.index(), count - 2);
}

// Tap and hold

#[test]
fn space_plays_on_key_down_and_a_long_first_press_changes_nothing() {
    let mut r = reader(&[long()]);
    r.space_down(0.0);
    assert!(r.playing() && !r.slowed());
    r.space_up(5.0);
    assert!(r.playing() && !r.slowed());
}

#[test]
fn a_tap_pauses_and_a_hold_does_not() {
    for (held, playing) in [(0.05, false), (HOLD_SECONDS - 0.01, false), (HOLD_SECONDS + 0.01, true), (4.0, true)] {
        let mut r = reader(&[long()]);
        r.play(0.0);
        r.space_down(0.1);
        assert!(r.playing() && r.slowed());
        r.space_up(0.1 + held);
        assert!(r.playing() == playing && !r.slowed(), "held for {held} s");
    }
}

#[test]
fn holding_space_is_exactly_half_speed_then_full_again() {
    let long = long();
    for wpm in [300, 600] {
        for hz in [60.0, 120.0] {
            let mut r = reader_at(std::slice::from_ref(&long), None, wpm);
            r.play(0.0);
            let mut now = 0.0;
            let read = |r: &mut Reader, now: &mut f64, seconds: f64, unit: f64| {
                while !r.tick(*now, 1.0 / hz) {
                    *now += 1.0 / hz;
                }
                let began = *now;
                let mut expected = 0.0;
                while *now - began < seconds {
                    *now += 1.0 / hz;
                    let before = r.index();
                    if r.tick(*now, 1.0 / hz) {
                        expected += long.tokens[before].weight * unit;
                        assert!((*now - began - expected).abs() < 1.01 / hz + 1e-6);
                    }
                }
                assert!(expected > seconds / 2.0);
            };
            while now < RAMP_SECONDS + 1.0 {
                now += 1.0 / hz;
                r.tick(now, 1.0 / hz);
            }
            r.space_down(now);
            read(&mut r, &mut now, 60.0, 120.0 / wpm as f64);
            r.space_up(now);
            read(&mut r, &mut now, 30.0, 60.0 / wpm as f64);
        }
    }
}

#[test]
fn switching_speed_by_hold_is_instant_and_keeps_the_words_share() {
    let mut r = reader(&[long()]);
    r.play(0.0);
    let left = r.deadline() - 0.1;
    r.space_down(0.1);
    assert!(near(r.deadline() - 0.1, left * 2.0));
    r.space_down(0.15); // key repeat
    assert!(near(r.deadline() - 0.1, left * 2.0));
    r.space_up(0.4);
    assert!(near(r.deadline() - 0.4, (left * 2.0 - 0.3) / 2.0));
}

#[test]
fn a_hold_that_runs_into_a_card_runs_it_at_half_speed() {
    let mut r = reader(&[chapter_with("C", &["go", "Name: Kim", "after words"], &[1])]);
    r.play(0.0);
    r.space_down(0.01);
    r.tick(r.deadline(), 0.0);
    let shown = r.deadline() - 10.0 * 60.0 / 300.0 * 2.0;
    assert!(r.token().tag == Tag::Card && r.slowed() && !r.holding());
    r.space_up(shown + 1.0);
    assert!(r.playing() && !r.slowed() && near(r.deadline(), shown + 1.0 + 1.5));
}

#[test]
fn pausing_any_other_way_ends_a_hold() {
    let stops: [fn(&mut Reader); 4] = [|r| r.pause(), |r| r.step(1), |r| r.jump(9), |r| r.go_to_chapter(0)];
    for stop in stops {
        let mut r = reader(&[long()]);
        r.play(0.0);
        r.space_down(0.1);
        stop(&mut r);
        assert!(!r.slowed() && !r.playing());
        r.space_up(3.0);
        assert!(!r.playing(), "the key coming up later does nothing");
    }
}

#[test]
fn without_the_ramp_every_word_is_full_speed() {
    let mut r = reader(&[long()]);
    r.ramp_enabled = false;
    r.play(10.0);
    assert!(r.ramp(10.0) == 1.0 && near(r.deadline(), 10.2));
}

// Sentences and chapters

#[test]
fn skip_goes_to_the_next_sentence_across_chapters_and_stops_at_the_end() {
    let mut r = reader(&[chapter("A", &["one two | three four", "five"]), chapter("B", &["six seven"])]);
    let seen: Vec<String> = (0..4)
        .map(|_| {
            r.skip(0.0);
            r.token().text.clone()
        })
        .collect();
    assert_eq!(seen, ["three", "five", "six", "six"]);
    assert!(r.chapter_index() == 1 && r.index() == 0);
}

#[test]
fn skip_and_rewind_are_opposites_and_keep_playing() {
    let mut r = reader(&[chapter("A", &["one two | three four | five six"])]);
    r.play(0.0);
    r.skip(1.0);
    assert!(r.token().text == "three" && r.playing() && near(r.deadline(), 1.0 + r.token().weight * 0.2 * 1.6));
    r.rewind(2.0);
    assert!(r.token().text == "one" && r.playing());
}

#[test]
fn going_to_a_chapter_lands_paused_on_its_first_word() {
    let mut r = reader(&[chapter("A", &["a a"]), chapter("B", &["b b"]), chapter("C", &["c c"])]);
    r.play(0.0);
    r.go_to_chapter(2);
    assert!((r.chapter_index(), r.index()) == (2, 0) && !r.playing());
    r.go_to_chapter(7);
    // Swift tries -1 here, which can't be asked for in Rust.
    r.go_to_chapter(usize::MAX);
    assert_eq!(r.chapter_index(), 2);
}

// A word that looks like the one before it

#[test]
fn a_repeated_word_blinks() {
    let mut r = reader(&[chapter("Loud", &["Bang! Bang! went it"])]);
    r.ramp_enabled = false;
    r.play(0.0);
    assert!(!r.blank(0.0), "nothing came before it");
    r.tick(0.2, 0.0);
    assert!(r.index() == 1 && r.blank(0.2) && r.blank(0.24));
    assert!(!r.blank(0.27), "back well before its time is up");
    r.tick(0.47, 0.0);
    assert!(r.index() == 2 && !r.blank(0.47), "a new word needs no blink");
}

#[test]
fn a_blink_never_takes_most_of_a_word() {
    let mut r = reader_at(&[chapter("Loud", &["I I I I"])], None, 1000);
    r.ramp_enabled = false;
    r.play(0.0);
    r.tick(0.0601, 0.0);
    assert!(r.index() == 1 && r.blank(0.0601));
    assert!(!r.blank(0.09), "a 78 ms word is blank for a third of it at most");
}

#[test]
fn a_paused_word_is_never_blank() {
    let mut r = reader(&[chapter("Loud", &["Bang! Bang! went it"])]);
    r.ramp_enabled = false;
    r.play(0.0);
    r.tick(0.2, 0.0);
    r.pause();
    assert!(!r.blank(0.2));
}

// Playing again after a break

fn story() -> Chapter {
    chapter("Story", &["one two three | four five six seven eight nine"])
}

/// Playing, then stopped on "seven" at about 1.5 s.
fn stopped_on_seven() -> (Reader, f64) {
    let mut r = reader(&[story()]);
    r.ramp_enabled = false;
    r.play(0.0);
    let mut now = 0.0;
    while r.token().text != "seven" {
        now += 0.01;
        r.tick(now, 0.0);
    }
    r.pause();
    (r, now)
}

#[test]
fn a_long_break_starts_the_sentence_again() {
    let (mut r, now) = stopped_on_seven();
    assert_eq!(r.token().text, "seven", "it still shows the word you stopped at");
    r.play(now + 60.0);
    assert_eq!(r.token().text, "four");
}

#[test]
fn a_short_break_carries_on_from_the_same_word() {
    let (mut r, now) = stopped_on_seven();
    r.play(now + 2.0);
    assert_eq!(r.token().text, "seven");
}

#[test]
fn a_book_opened_again_starts_the_sentence_again() {
    let (old, _) = stopped_on_seven();
    let mut r = reader_at(&[story()], Some(&old.position()), 300);
    assert_eq!(r.token().text, "seven");
    r.play(0.0);
    assert_eq!(r.token().text, "four");
}

#[test]
fn a_word_you_picked_is_where_it_starts() {
    let picks: [fn(&mut Reader); 2] = [
        |r| r.jump(7),
        |r| {
            r.step(1);
            r.step(-1);
        },
    ];
    for pick in picks {
        let (mut r, now) = stopped_on_seven();
        pick(&mut r);
        let picked = r.index();
        r.play(now + 60.0);
        assert_eq!(r.index(), picked);
    }
}

#[test]
fn a_long_break_on_a_card_stays_on_it() {
    let mut r = reader(&[chapter_with("Card", &["one two", "Name: Dave", "three"], &[1])]);
    r.ramp_enabled = false;
    r.play(0.0);
    let mut now = 0.0;
    while r.token().tag != Tag::Card {
        now += 0.01;
        r.tick(now, 0.0);
    }
    r.pause();
    r.play(now + 60.0);
    assert_eq!(r.token().tag, Tag::Card);
}
