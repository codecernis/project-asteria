//! The Settings window: every control, by real clicks, changes the setting it says, is saved and reaches the reader. The
//! sample plays only while Settings is in front.

use std::rc::Rc;
use std::sync::atomic::{AtomicUsize, Ordering};

use asteria_core::{Cards, Pacing, Pauses, ReadingFont, Settings, ThemeName};
use slint::winit_030::WinitWindowAccessor;
use slint::winit_030::winit::window::Window as Native;
use slint::{ComponentHandle, Model as _};

use super::harness::*;
use super::{until, wait};
use crate::app::App;
use crate::platform::{self, Choose, Held};
use crate::settings::SettingsPage;
use crate::ui::{Choices, Theme};

static FOLDERS: AtomicUsize = AtomicUsize::new(0);

fn key_to(window: &slint::Window, key: K) {
    window.with_winit_window(|w: &Native| {
        platform::post_key_with(w, true, key.0, key.1, Held::default());
        platform::post_key_with(w, false, key.0, key.1, Held::default());
    });
}

/// How many times the sample word changes in a while.
async fn changes(page: &Rc<SettingsPage>, seconds: f64) -> usize {
    let to = page.ui.global::<Choices>();
    let mut last = to.get_word();
    let mut changed = 0;
    let end = platform::now() + seconds;
    while platform::now() < end {
        wait(0.02).await;
        let now = to.get_word();
        if now != last {
            (last, changed) = (now, changed + 1);
        }
    }
    changed
}

pub async fn run(app: &Rc<App>) -> bool {
    let t = T::new(app);
    let folder = scratch(&t, "settings");
    let (shelf, watched) = (folder.join("Shelf"), folder.join("Drop Here"));
    std::fs::create_dir_all(&shelf).unwrap();
    std::fs::create_dir_all(&watched).unwrap();
    shelve(&t, &[("a", 3)], 4, 20);
    // This one watches the focus.
    app.model.borrow_mut().ignores_focus = false;
    front(app.ui.window()).await;
    t.open_id("a").await;
    t.key(SPACE).await;
    t.check("a book is reading", t.playing_within(1.0, true).await);
    t.check("no Settings window yet", app.settings.borrow().is_none());
    t.command((43, ",")).await;
    let opened = until(3.0, || app.settings.borrow().as_ref().is_some_and(|p| p.ui.window().is_visible())).await;
    if !t.check("⌘, opens Settings", opened) {
        return false;
    }
    let page = app.settings.borrow().clone().unwrap();
    let window = page.ui.window();
    front(window).await;
    t.check(format!("opening it pauses reading (Settings has the focus: {})", page.focused()), page.focused() && until(2.0, || !t.playing()).await);
    let at = t.at();
    for key in [H, L, SPACE] {
        key_to(window, key);
        wait(0.1).await;
    }
    t.check("h, l and Space there don't reach the reader", t.at() == at && !t.playing());

    let now = || app.model.borrow().settings().clone();
    let saved = || app.library().settings();
    let press = async |label: &str| {
        let found = press_in(window, label).await;
        if !found {
            println!("    nothing called {label:?} to click");
        }
        wait(0.15).await;
    };
    // The control clicked, the setting changed, and the file says the same.
    macro_rules! choose {
        ($label:expr, $what:expr, $done:expr) => {{
            press($label).await;
            let is: bool = $done(&now());
            t.check($what, is && saved() == now());
        }};
    }
    let reading = || app.model.borrow().reader.as_ref().map(|r| (r.pacing(), r.stops_at_chapter_end, r.idle_seconds, r.ramp_enabled)).unwrap();

    // Reading
    t.check("the sample plays while Settings is in front", changes(&page, 1.5).await >= 3);
    let speed = page.ui.global::<Choices>().get_wpm() as i64;
    choose!("Faster", "Faster is 25 more", |s: &Settings| s.default_wpm == Some(speed + 25));
    choose!("Slower", "Slower is 25 fewer", |s: &Settings| s.default_wpm == Some(speed));
    choose!("Faster", "(one up, for a new book)", |s: &Settings| s.default_wpm == Some(speed + 25));
    choose!("Start slowly after a pause", "the ramp switch turns it off", |s: &Settings| !s.ramp_up);
    t.check("in the open book too", !reading().3);
    for (label, value) in [("Pauses: Short", Pauses::Short), ("Pauses: Long", Pauses::Long), ("Pauses: Normal", Pauses::Normal), ("Pauses: Long", Pauses::Long)] {
        choose!(label, format!("{label}, and in the book"), |s: &Settings| s.pauses == value && reading().0.pauses == value);
    }
    for (label, value) in [("Status windows: Shorter", Cards::Shorter), ("Status windows: Longer", Cards::Longer), ("Status windows: Normal", Cards::Normal), ("Status windows: Until Space", Cards::Wait)] {
        choose!(label, format!("{label}, and in the book"), |s: &Settings| s.cards == value && reading().0 == Pacing { pauses: Pauses::Long, cards: value });
    }
    choose!("Stop at the end of each chapter", "stopping at chapters, in the book too", |s: &Settings| s.stops_at_chapter_end && reading().1);
    for (label, minutes) in [("Nod off: 10 min", 10), ("Nod off: 30", 30), ("Nod off: Never", 0), ("Nod off: 20", 20), ("Nod off: 10 min", 10)] {
        choose!(label, format!("{label}, in the book too"), |s: &Settings| s.idle_minutes == minutes && reading().2 == (minutes > 0).then_some(minutes as f64 * 60.0));
    }

    // Appearance
    press("Appearance").await;
    for (label, theme) in [("Theme: Paper", ThemeName::Paper), ("Theme: Night", ThemeName::Night), ("Theme: Everforest", ThemeName::Everforest), ("Theme: Mocha", ThemeName::Mocha), ("Theme: Paper", ThemeName::Paper)] {
        choose!(label, format!("{label} is saved"), |s: &Settings| s.theme == theme);
        let page_colour = crate::screen::colour(crate::screen::colours(theme).page);
        t.check("and goes on both windows", app.ui.global::<Theme>().get_page() == page_colour && page.ui.global::<Theme>().get_page() == page_colour);
    }
    for (label, face) in [("Typeface: Sans", ReadingFont::Sans), ("Typeface: Rounded", ReadingFont::Rounded), ("Typeface: Serif", ReadingFont::Serif), ("Typeface: Rounded", ReadingFont::Rounded)] {
        let word = t.reading().get_word();
        choose!(label, format!("{label} is saved"), |s: &Settings| s.font == face);
        wait(0.2).await;
        t.check("and the reader's word is drawn again", t.reading().get_word() != word);
    }
    let size = t.reading().get_reach();
    choose!("Bigger", "Bigger text", |s: &Settings| (s.text_scale - 1.1).abs() < 1e-9);
    t.check("bigger in the reader", t.reading().get_reach() > size);
    choose!("Smaller", "Smaller text", |s: &Settings| (s.text_scale - 1.0).abs() < 1e-9);
    choose!("Smaller", "Smaller again", |s: &Settings| (s.text_scale - 0.9).abs() < 1e-9);
    choose!("Show guide lines", "no guide lines", |s: &Settings| !s.guides);
    t.check("none in the reader", !t.reading().get_guides());
    press("Show the minimap").await;
    t.check("the minimap switch hides it, saved", !app.model.borrow().minimap_visible && app.library().load_progress().minimap_hidden == Some(true) && !t.reading().get_map_shown());
    choose!("Show the keys while paused", "no key hints", |s: &Settings| !s.key_hints);
    choose!("Only the word while reading", "only the word", |s: &Settings| s.word_only);

    // Library
    press("Library").await;
    app.stand_in.set(Some(|what| {
        FOLDERS.fetch_add(1, Ordering::Relaxed);
        let base = std::path::PathBuf::from(std::env::var_os("ASTERIA_HOME").unwrap()).join("scratch/settings");
        vec![base.join(if what == Choose::LibraryFolder { "Shelf" } else { "Drop Here" })]
    }));
    // The two Choose… buttons: the library folder's is the upper one.
    let chooses = || {
        let mut all: Vec<_> = controls(window).into_iter().filter(|c| c.label == "Choose…" && c.role != "AXStaticText").collect();
        all.sort_by(|a, b| a.y.total_cmp(&b.y));
        all
    };
    let found = chooses();
    t.check(format!("two Choose… buttons: {}", found.len()), found.len() == 2);
    if let Some(upper) = found.first() {
        click(window, upper.x, upper.y).await;
        wait(0.3).await;
    }
    t.check("Choose… moves the library", app.library().books_folder() == shelf.as_path() && !t.open());
    let written = || std::fs::read_to_string(t.home().join("library-folder")).unwrap_or_default();
    t.check("and writes it down", written() == shelf.to_string_lossy());
    press("Use Default").await;
    t.check("Use Default goes back", app.library().books_folder() == app.library().default_folder() && written().is_empty());
    app.stand_in.set(Some(|_| vec![std::path::PathBuf::from(std::env::var_os("ASTERIA_HOME").unwrap()).join("scratch/settings/Drop Here")]));
    press("Watched folder").await;
    t.check("the watch switch asks for a folder, and watches it", now().watching && now().watch_folder.as_deref() == Some(&*watched.to_string_lossy()) && app.watcher.borrow().is_some() && saved() == now());
    press("Watched folder").await;
    t.check("off again, and the watcher stops", !now().watching && app.watcher.borrow().is_none() && saved() == now());
    press("Watched folder").await;
    t.check("on without asking", now().watching && app.watcher.borrow().is_some());
    app.stand_in.set(Some(|_| vec![std::path::PathBuf::from(std::env::var_os("ASTERIA_HOME").unwrap()).join("scratch/settings/Shelf")]));
    if let Some(lower) = chooses().last() {
        click(window, lower.x, lower.y).await;
        wait(0.3).await;
    }
    t.check("the other Choose… changes the watched folder", now().watch_folder.as_deref() == Some(&*shelf.to_string_lossy()) && saved() == now());
    app.stand_in.set(None);

    // The sample, behind and closed
    press("Reading").await;
    t.check("the sample plays again on its tab", changes(&page, 1.5).await >= 3);
    if cfg!(target_os = "linux") && std::env::var_os("WAYLAND_DISPLAY").is_some() {
        println!("  not tried: the book in front of Settings, as Wayland lets no program bring its own window forward");
    } else {
        front(app.ui.window()).await;
        t.check("with the book in front it stands still", !page.focused() && changes(&page, 1.5).await == 0);
    }
    front(window).await;
    t.check("in front again, it plays", changes(&page, 1.5).await >= 3);
    // Typed into whichever window is in front, as a hand would.
    crate::platform::post_command(13);
    wait(0.5).await;
    t.check("⌘W closes Settings, not the app", !window.is_visible() && app.ui.window().is_visible());
    let word = page.ui.global::<Choices>().get_word();
    let still = changes(&page, 1.0).await;
    t.open_id("a").await;
    t.key(RIGHT).await;
    wait(0.5).await;
    t.check(format!("closed, it does nothing: {still} new words, {} themes", page.ui.global::<Choices>().get_themes().row_count()), still == 0 && page.ui.global::<Choices>().get_word() == word && page.ui.global::<Choices>().get_themes().row_count() == 4);
    t.close();
    shelve(&t, &[("b", 1)], 2, 20);
    t.open_id("b").await;
    t.check(format!("a book not opened before opens at the chosen speed: {}", t.wpm()), t.wpm() == speed + 25);
    t.ok()
}
