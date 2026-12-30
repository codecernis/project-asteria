//! Every key in the README, by real key events, and what each must not do.

use std::rc::Rc;
use std::sync::atomic::{AtomicUsize, Ordering};

use asteria_core::reader::HOLD_SECONDS;
use slint::ComponentHandle;

use super::harness::*;
use super::{until, wait};
use crate::app::App;
use crate::platform::{Choose, Held};
use crate::ui::{Over, Shelf};

static ASKED: AtomicUsize = AtomicUsize::new(0);

pub async fn run(app: &Rc<App>) -> bool {
    let t = T::new(app);
    shelve(&t, &[("a", 3), ("b", 3), ("c", 1)], 4, 20);
    app.model.borrow_mut().change(|s| s.ramp_up = false);
    wait(0.3).await;

    // The library: arrows, Return
    t.check("the library shows three books", t.shelf_cells() == 3 && !t.open());
    t.key(RIGHT).await;
    t.check("right picks the next book", app.model.borrow().selected == 1);
    t.key(RIGHT).await;
    t.key(RIGHT).await;
    t.check("right stops at the last", app.model.borrow().selected == 2);
    t.key(LEFT).await;
    t.check("left goes back one", app.model.borrow().selected == 1);
    let picked = t.books()[1].clone();
    t.key(RETURN).await;
    wait(0.6).await;
    t.check("Return opens the picked book, paused", app.model.borrow().reader.as_ref().is_some_and(|r| r.book().id == picked) && !t.playing());

    // Space
    let start = t.at().1;
    t.key(SPACE).await;
    t.check("Space, tapped, plays", t.playing_within(1.0, true).await);
    wait(1.2).await;
    t.check(format!("and words go by: {} to {}", start, t.at().1), t.at().1 >= start + 4);
    t.check("the screen is kept awake while reading", keeps_screen_on());
    t.key(SPACE).await;
    t.check("Space, tapped, pauses", t.playing_within(1.0, false).await);
    wait(0.3).await;
    t.check("and the screen is let go", !keeps_screen_on());

    // Held while reading: half speed until let go.
    t.key(SPACE).await;
    wait(0.5).await;
    t.down(SPACE);
    wait(HOLD_SECONDS + 0.2).await;
    let slowed = app.model.borrow().reader.as_ref().is_some_and(|r| r.slowed());
    let from = t.at().1;
    wait(1.2).await;
    let went = t.at().1 - from;
    t.check(format!("Space held is half speed: {went} words in 1.2 s at 300 wpm"), slowed && (2..=4).contains(&went));
    t.check(format!("and the footer says so: {}", t.reading().get_speed()), t.reading().get_speed().contains("half speed"));
    t.up(SPACE);
    wait(0.15).await;
    t.check("letting go is full speed again, still reading", t.playing() && !app.model.borrow().reader.as_ref().is_some_and(|r| r.slowed()));
    t.key(SPACE).await;
    t.playing_within(1.0, false).await;

    // Held from paused: reads at once, and as in Swift goes on after letting go.
    let from = t.at().1;
    t.down(SPACE);
    wait(HOLD_SECONDS + 0.6).await;
    t.check("Space held from paused reads at once", t.playing() && t.at().1 > from);
    t.up(SPACE);
    wait(0.2).await;
    t.check("and goes on once let go", t.playing());

    // ⌘ down ends a hold, as the Mac then drops the key's up. Linux doesn't, so there the hold goes on until the up.
    t.down(SPACE);
    wait(HOLD_SECONDS + 0.2).await;
    let was = app.model.borrow().reader.as_ref().is_some_and(|r| r.slowed());
    t.key_with((16, "y"), Held { command: true, ..Held::default() }).await;
    let slowed = app.model.borrow().reader.as_ref().is_some_and(|r| r.slowed());
    if cfg!(target_os = "macos") {
        t.check("⌘ down ends a hold", was && !slowed);
    } else {
        t.check("Ctrl down leaves a hold alone", was && slowed);
    }
    t.up(SPACE);
    wait(0.2).await;
    t.check("and the up that follows doesn't pause", t.playing());
    t.key(SPACE).await;
    t.check("Space still pauses after that", t.playing_within(1.0, false).await);

    // A repeat of Space does nothing more.
    t.down(SPACE);
    for _ in 0..5 {
        wait(0.03).await;
        t.repeat(SPACE);
    }
    t.up(SPACE);
    wait(0.2).await;
    t.check("a held Space's repeats are one press", t.playing());
    t.key(SPACE).await;
    t.playing_within(1.0, false).await;

    // Speed
    let wpm = t.wpm();
    t.key(RIGHT).await;
    t.check("right is 25 wpm faster", t.wpm() == wpm + 25);
    t.check("and the footer says it", t.reading().get_speed() == format!("{} wpm", wpm + 25).as_str());
    t.key(LEFT).await;
    t.key(LEFT).await;
    t.check("left is 25 wpm slower", t.wpm() == wpm - 25);
    t.key(RIGHT).await;

    // Text size
    t.key(UP).await;
    t.check("up is bigger text, saved", (t.text_scale() - 1.1).abs() < 1e-9 && app.library().settings().text_scale == t.text_scale());
    t.key(DOWN).await;
    t.key(DOWN).await;
    t.check("down is smaller text", (t.text_scale() - 0.9).abs() < 1e-9);
    t.command((24, "=")).await;
    t.check(format!("⌘= (⌘+ on the keyboard) is bigger text: {:.1}", t.text_scale()), (t.text_scale() - 1.0).abs() < 1e-9);
    t.key_with((24, "+"), Held { command: true, shift: true, ..Held::default() }).await;
    wait(0.2).await;
    t.check(format!("⇧⌘+ is bigger text: {:.1}", t.text_scale()), (t.text_scale() - 1.1).abs() < 1e-9);
    t.command((27, "-")).await;
    t.check(format!("⌘- is smaller text: {:.1}", t.text_scale()), (t.text_scale() - 1.0).abs() < 1e-9);
    app.model.borrow_mut().change(|s| s.text_scale = 1.0);
    app.refresh();

    // Words and sentences
    t.jump(0, 23);
    t.key(J).await;
    t.check("j is a word back", t.at() == (0, 22));
    t.key(KK).await;
    t.key(KK).await;
    t.check("k is a word forward", t.at() == (0, 24));
    t.key(BEFORE).await;
    t.check(format!("[ goes to the start of the sentence: {}", t.at().1), t.at() == (0, 20));
    t.key(AFTER).await;
    t.check(format!("] goes on a sentence: {}", t.at().1), t.at() == (0, 25));
    t.key(SPACE).await;
    t.playing_within(1.0, true).await;
    t.key(J).await;
    t.check("j pauses, then steps", !t.playing());

    // Chapters and the way back
    t.jump(1, 7);
    t.key(L).await;
    t.check("l is the next chapter", t.at() == (2, 0));
    t.key(H).await;
    t.check("h is the one before", t.at() == (1, 0));
    // A place read for a moment is one to go back to.
    t.jump(1, 7);
    t.key(RETURN).await;
    t.playing_within(1.0, true).await;
    t.key(RETURN).await;
    t.playing_within(1.0, false).await;
    let read = t.at();
    t.key(L).await;
    t.key(B).await;
    t.check(format!("b goes back to the word before the jump: {:?} for {read:?}", t.at()), t.at() == read && !t.playing());
    t.key(B).await;
    t.check("b again is where you jumped to", t.at() == (2, 0));
    t.key(B).await;

    // Capital letters
    t.jump(1, 7);
    t.key_with((37, "L"), Held { shift: true, ..Held::default() }).await;
    t.check("capital L works too", t.at() == (2, 0));
    t.key_with((4, "H"), Held { shift: true, ..Held::default() }).await;
    t.check("and capital H", t.at() == (1, 0));

    // Return
    t.key(RETURN).await;
    t.check("Return plays", t.playing_within(1.0, true).await);
    t.key(RETURN).await;
    t.check("Return pauses", t.playing_within(1.0, false).await);

    // The chapter list and m
    t.key(SPACE).await;
    t.playing_within(1.0, true).await;
    t.key(T_KEY).await;
    t.check("t opens the chapter list and pauses", until(1.0, || app.ui.global::<Over>().get_list_shown()).await && !t.playing());
    t.down(ESC);
    wait(0.1).await;
    for _ in 0..5 {
        t.repeat(ESC);
        wait(0.03).await;
    }
    t.up(ESC);
    wait(0.2).await;
    t.check("Esc closes the list, and its repeats don't close the book", t.open() && app.model.borrow().chapter_list.is_none());

    let shown = app.model.borrow().minimap_visible;
    t.key(M).await;
    wait(0.3).await;
    t.check("m, tapped, hides the minimap", app.model.borrow().minimap_visible != shown && app.library().load_progress().minimap_hidden == Some(shown));
    t.key(M).await;
    wait(0.3).await;
    t.check("and shows it again", app.model.borrow().minimap_visible == shown);
    t.down(M);
    wait(HOLD_SECONDS + 0.25).await;
    t.check("m, held, opens the page view", app.ui.global::<Over>().get_page_shown());
    t.down(ESC);
    wait(0.1).await;
    t.repeat(ESC);
    t.repeat(ESC);
    wait(0.05).await;
    t.up(ESC);
    wait(0.15).await;
    t.check("Esc closes the page view, and its repeats don't close the book", t.open() && !app.ui.global::<Over>().get_page_shown());
    t.up(M);
    wait(0.2).await;
    t.check("letting m go after that does nothing", app.model.borrow().minimap_visible == shown && !t.playing());

    // Other keys do nothing
    let before = (t.at(), t.wpm(), t.text_scale(), t.playing(), t.open());
    for key in [(0, "a"), (6, "z"), (12, "q"), (44, "/"), (18, "1"), (48, "\t")] {
        t.key(key).await;
    }
    t.check("keys that mean nothing do nothing", before == (t.at(), t.wpm(), t.text_scale(), t.playing(), t.open()));

    // Esc
    t.key(ESC).await;
    wait(0.6).await;
    t.check("Esc goes back to the library", !t.open());
    t.check("with the closed book picked, first", app.model.borrow().selected == 0 && t.books()[0] == picked && app.ui.global::<Shelf>().get_selected() == 0);
    // Again from further along: it's the book that stays picked, not the place in the grid.
    t.key(RIGHT).await;
    t.key(RIGHT).await;
    let third = t.books()[2].clone();
    t.key(RETURN).await;
    wait(0.5).await;
    t.key(ESC).await;
    wait(0.6).await;
    t.check("and the same from the third cover", t.books()[app.model.borrow().selected] == third && app.model.borrow().selected == 0);

    // The library's own keys
    app.stand_in.set(Some(|what| {
        if what == Choose::Books {
            ASKED.fetch_add(1, Ordering::Relaxed);
        }
        Vec::new()
    }));
    t.command((31, "o")).await;
    t.check("⌘O asks for books", ASKED.load(Ordering::Relaxed) == 1);
    app.stand_in.set(None);
    // The Delete key as the keyboard sends it: its letter isn't the one the menu item is registered with.
    crate::platform::post_command(51);
    wait(0.5).await;
    t.check(format!("⌘⌫ asks before deleting: {}", t.asks()), t.asking() && t.asks().contains("Trash"));
    let books = t.books();
    for key in [RIGHT, LEFT, SPACE, L, T_KEY] {
        t.key(key).await;
    }
    t.check("other keys do nothing while it asks", t.asking() && !t.open() && app.model.borrow().selected == 0);
    t.key(ESC).await;
    t.check("Esc cancels, and nothing went", !t.asking() && t.books() == books);
    t.command((43, ",")).await;
    let open = until(2.0, || app.settings.borrow().as_ref().is_some_and(|p| p.ui.window().is_visible())).await;
    t.check("⌘, opens Settings", open);
    if let Some(page) = app.settings.borrow().clone() {
        page.close();
    }
    wait(0.2).await;
    t.ok()
}
