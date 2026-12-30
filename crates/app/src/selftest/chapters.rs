//! The chapter list: opening, searching, picking, and no key lost as it closes.

use std::rc::Rc;

use slint::{ComponentHandle, Model as _};

use super::harness::*;
use super::{until, wait};
use crate::app::App;
use crate::ui::Over;

pub async fn run(app: &Rc<App>) -> bool {
    let t = T::new(app);
    // Two pages of front matter, so "Chapter 12" isn't on row 12.
    let mut names = vec!["Prologue".to_string(), "Foreword".to_string()];
    names.extend((1..=40).map(|c| format!("Chapter {c}")));
    let chapters: Vec<_> = names.iter().enumerate().map(|(i, n)| (n.as_str(), plain(&format!("c{i}w"), 2, 20))).collect();
    pack(&app.library().books_folder().to_path_buf(), "a", "Selftest chapters", &chapters, 5);
    t.reload();
    t.open_id("a").await;
    t.reader(|r| {
        r.ramp_enabled = false;
        r.go_to_chapter(5);
        r.jump(10);
    });
    let over = app.ui.global::<Over>();
    let list = || app.model.borrow().chapter_list.clone();
    let title = |row: usize| list().and_then(|l| l.matches.get(row).map(|&c| names[c].clone())).unwrap_or_default();
    let open = async |t: &T| {
        t.key(T_KEY).await;
        let shown = until(1.0, || over.get_list_shown()).await;
        wait(0.2).await;
        shown
    };

    t.key(SPACE).await;
    t.playing_within(1.0, true).await;
    t.check("t opens the list and pauses", open(&t).await && !t.playing());
    t.check("with every chapter, the current one picked", list().is_some_and(|l| l.matches.len() == names.len() && l.selected == 5));
    t.check("and its row is on screen, marked", over.get_rows().iter().any(|r| r.row == 5 && r.current && r.picked));

    t.key((18, "1")).await;
    t.key((19, "2")).await;
    wait(0.2).await;
    t.check(format!("typing 12 fills the box: {:?}", over.get_query()), over.get_query() == "12");
    t.check(format!("and puts chapter 12 first: {:?}", title(0)), title(0) == "Chapter 12" && over.get_rows().row_data(0).is_some_and(|r| r.title == "Chapter 12" && r.picked));
    t.key(RETURN).await;
    wait(0.3).await;
    t.check(format!("Return goes to it, paused, first word: {:?}", t.at()), list().is_none() && !over.get_list_shown() && t.at() == (13, 0) && !t.playing());

    // Arrows
    open(&t).await;
    t.key(DOWN).await;
    t.key(DOWN).await;
    t.check("down moves the pick", list().is_some_and(|l| l.selected == 15));
    t.key(UP).await;
    t.check("up moves it back", list().is_some_and(|l| l.selected == 14));
    t.check("the screen shows the same row", over.get_rows().iter().any(|r| r.row == 14 && r.picked));
    t.key(RETURN).await;
    wait(0.3).await;
    t.check("Return goes to the picked one", t.at() == (14, 0));

    // Esc
    t.reader(|r| r.jump(10));
    let here = t.at();
    open(&t).await;
    t.key(ESC).await;
    wait(0.2).await;
    t.check("Esc closes it and nothing moves", list().is_none() && t.open() && t.at() == here);

    // t in the empty box is a letter
    open(&t).await;
    t.key(T_KEY).await;
    wait(0.2).await;
    t.check(format!("t in the empty box is typed: {:?}", over.get_query()), list().is_some_and(|l| l.query == "t"));
    t.key((4, "h")).await;
    t.key((14, "e")).await;
    wait(0.2).await;
    t.check(format!("so \"the\" can be typed, and h doesn't act as a key: {:?}", over.get_query()), over.get_query() == "the" && t.at() == here);
    t.check("a search that finds nothing says so", over.get_count() == 0);
    t.key(RETURN).await;
    t.check("Return with nothing found stays put", t.at() == here);
    t.key(ESC).await;
    wait(0.2).await;

    // The t that opened it, still held, isn't the start of a search.
    t.down(T_KEY);
    wait(0.3).await;
    for _ in 0..5 {
        t.repeat(T_KEY);
        wait(0.03).await;
    }
    t.up(T_KEY);
    wait(0.2).await;
    t.check(format!("a held t types nothing: {:?}", over.get_query()), list().is_some_and(|l| l.query.is_empty()));
    t.key(ESC).await;
    wait(0.2).await;

    // A key pressed straight after the list closes is never lost. No waiting between the two.
    let (mut by_return, mut by_esc) = (0, 0);
    for round in 0..20 {
        t.jump(5, 10);
        open(&t).await;
        let close = if round % 2 == 0 { RETURN } else { ESC };
        for key in [close, L] {
            t.down(key);
            t.up(key);
        }
        if until(0.5, || t.at().0 == 6).await {
            if round % 2 == 0 { by_return += 1 } else { by_esc += 1 }
        }
        wait(0.1).await;
        if list().is_some() {
            t.key(ESC).await;
        }
    }
    t.check(format!("a key straight after Return closes the list is never lost: {by_return} of 10"), by_return == 10);
    t.check(format!("nor after Esc: {by_esc} of 10"), by_esc == 10);

    // Clicks
    t.jump(5, 10);
    open(&t).await;
    t.check("a click on a row goes there", t.press("Chapter 6").await && until(1.0, || t.at() == (7, 0)).await && list().is_none());
    open(&t).await;
    t.click(20.0, t.size().1 / 2.0).await;
    wait(0.2).await;
    t.check("a click outside closes the list", list().is_none() && t.at() == (7, 0));
    t.ok()
}
