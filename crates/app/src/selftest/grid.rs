//! The library with 55 books: arrows and the ring, Return, clicks on covers, scrolling there and back without dropping
//! frames, each cover decoded once, and how long a launch takes.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use slint::winit_030::WinitWindowAccessor;
use slint::{ComponentHandle, RenderingState};

use super::harness::*;
use super::{until, wait};
use crate::app::App;
use crate::platform::{self, Clock};
use crate::ui::Shelf;

/// Gaps between frames longer than one and a half, how many frames, and the longest, for as long as `each` wants more.
async fn frames(app: &Rc<App>, seconds: f64, each: impl Fn() -> bool + 'static) -> (usize, usize, f64) {
    let log = Rc::new(RefCell::new((0usize, 0usize, 0.0f64, 0.0f64)));
    let to = log.clone();
    let clock = app.ui.window().with_winit_window(|window| {
        Clock::new(window, move |frame| {
            if !each() {
                return;
            }
            let mut log = to.borrow_mut();
            let (late, count, longest, last) = &mut *log;
            if *last > 0.0 {
                let gap = frame.shown_at - *last;
                if gap > frame.length * 1.5 {
                    *late += 1;
                    println!("    late: frame {count}, {:.1} ms", gap * 1000.0);
                }
                *longest = longest.max(gap);
            }
            (*last, *count) = (frame.shown_at, *count + 1);
        })
    }).flatten();
    let Some(clock) = clock else { return (usize::MAX, 0, 0.0) };
    clock.run(true);
    wait(seconds).await;
    clock.run(false);
    let log = log.borrow();
    (log.0, log.1, log.2)
}

/// How many times the list is scrolled from one end to the other, about half a second each.
const WAYS: usize = 40;

pub async fn library(app: &Rc<App>) -> bool {
    let t = T::new(app);
    let shelf = app.ui.global::<Shelf>();
    let books = t.books();
    if !t.check(format!("55 books listed: {}", books.len()), books.len() == 55 && t.shelf_cells() == 55) {
        return false;
    }
    let with_cover = books.iter().filter(|id| app.library().cover(id).is_some()).count();
    let decodes = || app.shelf.borrow().covers.decodes;
    until(20.0, || decodes() >= with_cover).await;
    wait(0.5).await;
    t.check(format!("every cover is decoded: {} of {with_cover}", decodes()), decodes() == with_cover);

    // Arrows and the ring
    let columns = app.model.borrow().columns;
    let selected = || app.model.borrow().selected;
    let ring = || (shelf.get_ring_x(), shelf.get_ring_y());
    let first = ring();
    t.key(RIGHT).await;
    t.check(format!("right moves one, the ring with it ({columns} columns)"), selected() == 1 && shelf.get_selected() == 1 && ring().0 > first.0 && ring().1 == first.1);
    t.key(DOWN).await;
    t.check("down moves a row", selected() == 1 + columns && ring().1 > first.1);
    t.key(UP).await;
    t.key(LEFT).await;
    t.check("up and left come back", selected() == 0 && ring() == first);
    t.key(UP).await;
    t.check("up from the top row stays", selected() == 0);
    for _ in 0..columns {
        t.key(RIGHT).await;
    }
    t.check("right goes on to the next row, without gliding across", selected() == columns && !shelf.get_ring_glides());
    let rows = 55usize.div_ceil(columns);
    for _ in 0..rows + 2 {
        t.key(DOWN).await;
    }
    wait(0.3).await;
    t.check(format!("down to the last row and no further: {}", selected()), selected() / columns == rows - 1);
    t.check("with the picked book scrolled into view", app.shelf.borrow().cover_in_window(selected(), &app.ui).is_some());

    // Return
    let picked = selected();
    t.key(RETURN).await;
    wait(0.6).await;
    t.check("Return opens the picked book", app.model.borrow().reader.as_ref().is_some_and(|r| r.book().id == books[picked]));
    t.key(ESC).await;
    wait(0.7).await;

    // Clicks open the right cover, near the top and after scrolling.
    let cover_at = |i: usize| app.shelf.borrow().cover_in_window(i, &app.ui);
    let mut right = Vec::new();
    // Which of the covers wholly on screen, so it works at any window size and place in the list.
    for (scroll_to, offset) in [(0.0f32, 0usize), (0.0, 3), (0.0, usize::MAX), (-900.0, 2), (-1960.0, usize::MAX)] {
        // Setting it from here doesn't stop at the last row by itself.
        let scroll_to = scroll_to.max(shelf.get_grid_height() - shelf.get_content_height());
        shelf.set_scroll(scroll_to);
        wait(0.3).await;
        let now = t.books();
        let visible = || (0..55).filter(|&i| cover_at(i).is_some()).collect::<Vec<usize>>();
        // A short window can fall between two rows with no cover whole: on a little until one is.
        let mut further = 0.0;
        while visible().is_empty() && further < 400.0 {
            further += 40.0;
            shelf.set_scroll(scroll_to - further);
            wait(0.1).await;
        }
        let seen = visible();
        let Some(&i) = seen.get(offset.min(seen.len().saturating_sub(1))) else {
            println!("    no cover in view at scroll {scroll_to}: it is at {}, the grid {} of {} tall", shelf.get_scroll(), shelf.get_grid_height(), shelf.get_content_height());
            right.push(false);
            continue;
        };
        let [x, y, w, h] = cover_at(i).unwrap_or_default();
        t.click(f64::from(x + w / 2.0), f64::from(y + h / 2.0)).await;
        wait(0.6).await;
        let opened = app.model.borrow().reader.as_ref().map(|r| r.book().id.clone());
        right.push(opened.as_deref() == Some(now[i].as_str()));
        if opened.as_deref() != Some(now[i].as_str()) {
            println!("    cover {i} at scroll {scroll_to}: opened {opened:?}, wanted {}", now[i]);
        }
        t.key(ESC).await;
        wait(0.7).await;
    }
    t.check(format!("five clicks open the covers clicked: {right:?}"), right.iter().all(|&ok| ok));

    // Scrolling there and back
    shelf.set_scroll(0.0);
    wait(0.5).await;
    let tall = shelf.get_content_height() - shelf.get_grid_height();
    let idle = frames(app, 2.0, || true).await;
    let (before, drawn) = (decodes(), Rc::new(Cell::new(0usize)));
    let to = drawn.clone();
    let _ = app.ui.window().set_rendering_notifier(move |state, _| {
        if matches!(state, RenderingState::AfterRendering) {
            to.set(to.get() + 1);
        }
    });
    let trips = Rc::new(Cell::new(0usize));
    let (count, weak, down) = (trips.clone(), Rc::downgrade(app), Cell::new(true));
    let began = platform::now();
    let ended = Rc::new(Cell::new(0.0));
    let done = ended.clone();
    let scrolled = frames(app, 25.0, move || {
        let Some(app) = weak.upgrade() else { return false };
        if count.get() >= WAYS {
            if done.get() == 0.0 {
                done.set(platform::now());
            }
            return false;
        }
        let at = -app.ui.global::<Shelf>().get_scroll();
        if down.get() && at >= tall - 0.5 || !down.get() && at <= 0.5 {
            down.set(!down.get());
            count.set(count.get() + 1);
        }
        app.ui.window().with_winit_window(|w| platform::post_wheel(w, if down.get() { -60 } else { 60 }));
        true
    }).await;
    t.check(format!("scrolled {tall:.0} pt there and back, {} of {WAYS} ways, in {:.1} s, {} frames drawn", trips.get(), ended.get() - began, drawn.get()), trips.get() == WAYS);
    t.check(format!("frames dropped while scrolling: {} of {} (longest {:.1} ms); standing still: {} of {}", scrolled.0, scrolled.1, scrolled.2 * 1000.0, idle.0, idle.1),
        scrolled.0 <= idle.0);
    t.check(format!("scrolling decodes nothing again: {} then {}", before, decodes()), decodes() == before);
    t.ok()
}

/// From the process starting to the first frame drawn.
pub fn launch(app: &Rc<App>) {
    let first = Rc::new(Cell::new(0.0f64));
    let to = first.clone();
    let _ = app.ui.window().set_rendering_notifier(move |state, _| {
        if matches!(state, RenderingState::AfterRendering) && to.get() == 0.0 {
            to.set(since_start());
        }
    });
    let app = app.clone();
    let _ = slint::spawn_local(async move {
        let t = T::new(&app);
        until(10.0, || first.get() > 0.0).await;
        let with_cover = t.books().iter().filter(|id| app.library().cover(id).is_some()).count();
        until(10.0, || app.shelf.borrow().covers.decodes >= with_cover).await;
        let covers = since_start();
        println!("launch_ms={:.0}", first.get() * 1000.0);
        println!("covers_ms={:.0}", covers * 1000.0);
        t.check(format!("the first frame with {} books: {:.0} ms after the process began", t.books().len(), first.get() * 1000.0), first.get() > 0.0 && first.get() < 1.0);
        t.check(format!("and every cover ready: {:.0} ms", covers * 1000.0), covers < 1.5);
        super::end("launch", t.ok());
    });
}

/// Seconds since the system started this process.
#[cfg(target_os = "linux")]
fn since_start() -> f64 {
    crate::platform::since_start()
}

/// Seconds since the system started this process.
#[cfg(target_os = "macos")]
fn since_start() -> f64 {
    // SAFETY: it fills in the struct it's given, whose size it's told.
    let began = unsafe {
        let mut info: libc::proc_bsdinfo = std::mem::zeroed();
        let size = size_of::<libc::proc_bsdinfo>() as i32;
        let got = libc::proc_pidinfo(libc::getpid(), libc::PROC_PIDTBSDINFO, 0, (&raw mut info).cast(), size);
        if got != size {
            return f64::NAN;
        }
        info.pbi_start_tvsec as f64 + info.pbi_start_tvusec as f64 / 1e6
    };
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(f64::NAN, |now| now.as_secs_f64() - began)
}
