//! The blink between two words alike, a sentence started again after a break, status windows, nodding off, and stopping
//! at a chapter's end.

use std::rc::Rc;

use asteria_core::reader::{BREAK_SECONDS, HOLD_SECONDS};
use asteria_core::{Cards, Tag};
use slint::ComponentHandle;

use super::harness::*;
use super::{until, wait};
use crate::app::App;
use crate::platform;

/// How many red pixels are on the word's row.
fn red(t: &T) -> usize {
    let Some(picture) = shot(t.app.ui.window()) else { return usize::MAX };
    let density = f64::from(t.app.ui.window().scale_factor());
    let place = t.app.screen.borrow().colours.place;
    let to = t.reading();
    let (y, reach, width) = (f64::from(to.get_centre_y()), f64::from(to.get_reach()), t.size().0 - 110.0);
    let mut found = 0;
    let mut row = y - reach * 0.6;
    while row < y + reach * 0.6 {
        found += (0..width as usize).filter(|&x| near(pixel(&picture, x as f64, row, density), place, 40)).count();
        row += 1.0;
    }
    found
}

pub async fn blink(app: &Rc<App>) -> bool {
    let t = T::new(app);
    // Five alike in a row, then sentences of twelve.
    let mut text = words("one two three four five six the the the the the");
    text.extend((0..80).map(|i| words(&format!("w{i}")).remove(0)));
    pack(&app.library().books_folder().to_path_buf(), "a", "Selftest blink", &[("Chapter 1", vec![text])], 12);
    t.reload();
    t.open_id("a").await;
    t.reader(|r| {
        r.ramp_enabled = false;
        r.jump(2);
    });
    let to = t.reading();
    let (mut blinks, mut began, mut bare, mut back) = (Vec::new(), None, None, true);
    t.key(SPACE).await;
    until(1.0, || t.playing()).await;
    let end = platform::now() + 5.0;
    while t.at().1 < 12 && platform::now() < end {
        let shown = to.get_word_shown();
        if !shown && began.is_none() {
            began = Some(platform::now());
            if bare.is_none() {
                bare = Some(red(&t));
            }
        } else if shown && let Some(at) = began.take() {
            blinks.push(((platform::now() - at) * 1000.0).round());
            if blinks.len() == 2 {
                back = red(&t) > 0;
            }
        }
        wait(0.003).await;
    }
    t.check(format!("five alike in a row blink four times, of {blinks:?} ms"), blinks.len() == 4 && blinks.iter().all(|&ms| ms > 20.0 && ms < 120.0));
    t.check(format!("nothing red is on screen during a blink: {bare:?} pixels"), bare == Some(0));
    t.check("and the word comes back with its red letter", back);

    // A short break carries on; a long one starts the sentence again. Sentences start at 0, 12, 24…
    for (pause, again) in [(1.0, false), (BREAK_SECONDS + 1.0, true)] {
        if !t.playing() {
            t.key(SPACE).await;
        }
        until(8.0, || t.at().1 % 12 >= 6).await;
        t.key(SPACE).await;
        t.playing_within(1.0, false).await;
        let stopped = t.at().1;
        wait(pause).await;
        let still = t.at().1 == stopped;
        t.key(SPACE).await;
        t.playing_within(1.0, true).await;
        let now = t.at().1;
        let start = stopped - stopped % 12;
        let right = if again { (start..=start + 1).contains(&now) } else { now >= stopped };
        t.check(format!("stopped {} words into a sentence for {pause:.0} s: carried on {} words in", stopped - start, now as isize - start as isize), still && right);
    }
    t.key(SPACE).await;
    t.ok()
}

pub async fn cards(app: &Rc<App>) -> bool {
    let t = T::new(app);
    let mut chapter = words("before the window comes up here");
    chapter.extend(card("[Level Up!]\nName: Dave\nClass: Accountant\nStrength: 4", 8.0));
    chapter.extend((0..200).map(|i| words(&format!("w{i}")).remove(0)));
    pack(&app.library().books_folder().to_path_buf(), "a", "Selftest cards", &[("Chapter 1", vec![chapter])], 6);
    t.reload();
    t.open_id("a").await;
    let card_at = 6;
    let to = t.reading();
    let come_up = async |t: &T| {
        t.reader(|r| {
            r.ramp_enabled = false;
            r.jump(3);
        });
        t.key(SPACE).await;
        let up = until(3.0, || t.token().tag == Tag::Card).await;
        wait(0.15).await;
        up && t.playing() && t.reading().get_card_shown()
    };

    t.check("a status window comes up and reading goes on by itself", come_up(&t).await);
    // 8 plain words at the speed it's at.
    let stays = 8.0 * 60.0 / t.wpm() as f64;
    t.check(format!("with its title: {:?}", to.get_card_title()), to.get_card_title() == "[Level Up!]");
    t.check("after its time the words come again", until(stays + 1.0, || t.at().1 > card_at && !to.get_card_shown()).await && t.playing());
    t.key(SPACE).await;

    come_up(&t).await;
    t.key(SPACE).await;
    wait(0.1).await;
    t.check("Space, tapped, skips it", t.at().1 == card_at + 1 && t.playing());
    t.key(SPACE).await;

    come_up(&t).await;
    t.down(SPACE);
    wait(stays + 0.8).await;
    t.check(format!("Space held keeps it open past its time, saying {:?}", to.get_card_countdown()), t.at().1 == card_at && to.get_card_countdown() == "held");
    t.up(SPACE);
    wait(0.25).await;
    t.check("letting go doesn't snatch it away", t.at().1 == card_at);
    t.check("and then it goes on", until(stays + 1.0, || t.at().1 > card_at).await && t.playing());
    t.key(SPACE).await;

    come_up(&t).await;
    t.key(RETURN).await;
    wait(stays + 0.5).await;
    t.check(format!("Return pauses on it: {:?}", to.get_card_countdown()), !t.playing() && t.at().1 == card_at && to.get_card_countdown() == "paused");
    t.key(RETURN).await;
    t.check("and Return again plays", t.playing_within(1.0, true).await && t.at().1 == card_at);
    t.key(RETURN).await;
    t.playing_within(1.0, false).await;

    // Until Space
    app.model.borrow_mut().change(|s| s.cards = Cards::Wait);
    app.refresh();
    t.check("set to wait: a status window comes up", come_up(&t).await);
    wait(0.3).await;
    t.check("the screen may sleep while it waits", !keeps_screen_on());
    wait(stays + 1.0).await;
    t.check(format!("it stays after its time, saying {:?}", to.get_card_countdown()), t.at().1 == card_at && t.playing() && to.get_card_countdown() == "space to go on");
    t.key(SPACE).await;
    wait(0.3).await;
    t.check("Space goes on, and the screen is kept awake again", t.at().1 > card_at && t.playing() && keeps_screen_on());
    t.key(SPACE).await;
    t.ok()
}

/// A short chapter, then two more, and a place a few words from the first one's end.
async fn near_the_end(t: &T) {
    shelve(t, &[("a", 3)], 2, 20);
    t.open_id("a").await;
    t.reader(|r| {
        r.ramp_enabled = false;
        r.jump(30);
    });
}

pub async fn nodoff(app: &Rc<App>) -> bool {
    let t = T::new(app);
    near_the_end(&t).await;
    t.key(SPACE).await;
    t.playing_within(1.0, true).await;
    let pressed = t.at();
    // Minutes in real life; a second here.
    t.reader(|r| r.idle_seconds = Some(1.0));
    t.check("with no key pressed it stops at the chapter's end", until(10.0, || !t.playing()).await && t.at() == (1, 0));
    wait(0.2).await;
    let notice = t.reading().get_notice();
    t.check(format!("and says why: {notice:?}"), notice.starts_with("No key for a while"));
    t.check("with the place saved there", app.library().load_progress().places.get("a").is_some_and(|p| p.position.chapter == 1));
    t.check("and lets the screen sleep", !keeps_screen_on());
    t.key(B).await;
    wait(0.2).await;
    t.check(format!("b goes back to where the last key was: {:?}, pressed at {pressed:?}", t.at()), t.at().0 == 0 && t.at().1.abs_diff(pressed.1) <= 2);
    // A key starts the clock again.
    t.reader(|r| {
        r.idle_seconds = Some(3.0);
        r.jump(30);
    });
    t.key(SPACE).await;
    t.playing_within(1.0, true).await;
    wait(1.0).await;
    t.key(RIGHT).await;
    t.check("a key in time reads on into the next chapter", until(10.0, || t.at().0 == 1 && t.at().1 > 3).await && t.playing());
    t.key(SPACE).await;
    t.ok()
}

pub async fn chapterend(app: &Rc<App>) -> bool {
    let t = T::new(app);
    app.model.borrow_mut().change(|s| s.stops_at_chapter_end = true);
    near_the_end(&t).await;
    t.key(SPACE).await;
    t.playing_within(1.0, true).await;
    t.check("it stops at the chapter's end, on the next one's first word", until(10.0, || !t.playing()).await && t.at() == (1, 0));
    wait(0.2).await;
    let notice = t.reading().get_notice();
    t.check(format!("and says so: {notice:?}"), notice == "End of the chapter. Space reads on.");
    t.check("with the place saved", app.library().load_progress().places.get("a").is_some_and(|p| p.position.chapter == 1));
    t.key(SPACE).await;
    wait(HOLD_SECONDS + 0.5).await;
    t.check("Space reads on", t.playing() && t.at().1 > 0 && t.reading().get_notice().is_empty());
    t.key(SPACE).await;
    // And the last page of the book.
    t.jump(2, 38);
    t.key(SPACE).await;
    t.check("the book ends", until(8.0, || t.reading().get_finished() && !t.playing()).await);
    wait(0.3).await;
    t.check("and the last page is up, with its title", t.reading().get_end_title() == "Selftest a");
    t.key(ESC).await;
    wait(0.4).await;
    t.check("Esc from the last page goes to the library", !t.open());
    t.ok()
}
