//! The strip picks words by click and drag; `m` held opens the page view.

use std::rc::Rc;

use asteria_core::reader::HOLD_SECONDS;
use asteria_core::{Metrics, MinimapLayout};
use slint::{ComponentHandle, LogicalPosition};

use super::harness::*;
use super::{until, wait};
use crate::app::App;
use crate::map;
use crate::platform::Mouse;
use crate::ui::Over;

/// The strip starts below the title bar.
const TOP: f64 = 28.0;

pub async fn run(app: &Rc<App>) -> bool {
    let t = T::new(app);
    // Long enough that the strip scrolls.
    pack(&app.library().books_folder().to_path_buf(), "a", "Selftest map", &[("Chapter 1", plain("w", 150, 40))], 8);
    t.reload();
    t.open_id("a").await;
    t.reader(|r| {
        r.ramp_enabled = false;
        r.jump(0);
    });
    wait(0.3).await;
    let (width, _) = t.size();
    let chapter = app.model.borrow().reader.as_ref().map(|r| r.chapter().clone()).unwrap();
    let layout = MinimapLayout::new(chapter, map::WIDTH, Metrics::strip());
    let offset = || app.screen.borrow_mut().map().map_or(0.0, |m| m.offset());
    // Where a word's bar is on screen.
    let spot = |token: usize| {
        let (x, y) = layout.rects(token).next().unwrap().center();
        (width - map::WIDTH + x, TOP + y - offset())
    };

    t.check("the minimap is shown", app.model.borrow().minimap_visible && t.reading().get_map_shown());
    t.key(SPACE).await;
    t.playing_within(1.0, true).await;
    let (x, y) = spot(130);
    t.click(x, y).await;
    wait(0.2).await;
    t.check(format!("a click on the strip picks that word and pauses: {} for 130", t.at().1), t.at().1 == 130 && !t.playing());
    t.check("and the place is saved", app.library().load_progress().places.contains_key("a"));

    // Drag: the strip stays still under the pointer.
    let (from, to) = (spot(90), spot(300));
    let was = offset();
    t.mouse(Mouse::Down, from.0, from.1);
    wait(0.1).await;
    t.check(format!("button down picks at once: {} for 90", t.at().1), t.at().1 == 90);
    for i in 1..=10 {
        let f = f64::from(i) / 10.0;
        t.mouse(Mouse::Drag, from.0 + (to.0 - from.0) * f, from.1 + (to.1 - from.1) * f);
        wait(0.03).await;
    }
    wait(0.1).await;
    t.check(format!("a drag follows the pointer: {} for 300, the strip still", t.at().1), t.at().1 == 300 && offset() == was);
    t.mouse(Mouse::Up, to.0, to.1);
    wait(0.2).await;

    // Far off, the strip scrolls, and nothing spills above it.
    t.reader(|r| r.jump(5000));
    wait(0.3).await;
    t.check(format!("far into the chapter the strip has scrolled: {:.0} pt", offset()), offset() > 200.0);
    let (x, y) = spot(4990);
    t.click(x, y).await;
    t.check(format!("a click on the scrolled strip picks the right word: {} for 4990", t.at().1), t.at().1 == 4990);
    if let Some(picture) = shot(app.ui.window()) {
        let density = f64::from(app.ui.window().scale_factor());
        let panel = app.screen.borrow().colours.panel;
        let spilt = (0..110).flat_map(|x| (1..27).map(move |y| (x, y)))
            .filter(|&(x, y)| !near(pixel(&picture, width - map::WIDTH + f64::from(x), f64::from(y), density), panel, 6)).count();
        t.check(format!("no bar is drawn above the strip: {spilt} points differ from the panel"), spilt == 0);
    } else {
        t.check("a picture of the window", false);
    }

    // m held: the page view, back to reading on letting go.
    t.reader(|r| r.jump(400));
    t.key(SPACE).await;
    t.playing_within(1.0, true).await;
    t.down(M);
    wait(HOLD_SECONDS + 0.3).await;
    let over = app.ui.global::<Over>();
    t.check("m held opens the page view and reading stops", over.get_page_shown() && !t.playing());
    let at = t.at().1;
    wait(0.5).await;
    t.check("no word moves while it's up", t.at().1 == at);
    t.up(M);
    wait(0.3).await;
    t.check("letting go closes it and reads on", !over.get_page_shown() && until(1.0, || t.playing()).await);

    // A click in it moves the place and stays paused.
    t.down(M);
    wait(HOLD_SECONDS + 0.3).await;
    let (w, h) = t.size();
    let (page_w, page_h) = (f64::from(over.get_page_width()), f64::from(over.get_page_height()));
    let here = t.at().1;
    let (x, y) = (page_w * 0.3, page_h * 0.25);
    let expected = app.over.borrow_mut().page().map(|p| p.pick(x, y));
    t.click((w - page_w) / 2.0 + x, (h - page_h) / 2.0 + y).await;
    wait(0.2).await;
    let picked = t.at().1;
    t.check(format!("a click in the page view picks the word under it: {picked}, expected {expected:?}, from {here}"), Some(picked) == expected && picked != here);
    let offset_was = over.get_page_offset();
    let middle = LogicalPosition::new((w / 2.0) as f32, (h / 2.0) as f32);
    app.ui.window().dispatch_event(slint::platform::WindowEvent::PointerScrolled { position: middle, delta_x: 0.0, delta_y: -200.0 });
    wait(0.3).await;
    t.check(format!("the page view scrolls: {offset_was:.0} to {:.0}", over.get_page_offset()), over.get_page_offset() > offset_was);
    t.up(M);
    wait(0.4).await;
    t.check("after a click, letting go stays paused at the picked word", !over.get_page_shown() && !t.playing() && t.at().1 == picked);
    let saved = app.library().load_progress().places.get("a").map(|p| p.position.clone());
    t.check("and that place is saved", saved.is_some() && saved == app.model.borrow().reader.as_ref().map(|r| r.position()));
    t.ok()
}
