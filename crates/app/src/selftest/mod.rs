//! Checks that need the real window, display and event queue. Run with `asteria-app --selftest NAME` and a home of its own.

mod anchor;
mod books;
mod chapters;
mod grid;
mod harness;
mod keys;
mod look;
mod marks;
mod minimap;
mod motion;
mod resume;
mod safety;
mod settings;
mod timing;

use std::cell::RefCell;
use std::future::Future;
use std::rc::Rc;
use std::task::{Poll, Waker};
use std::time::Duration;

use slint::winit_030::WinitWindowAccessor;
use slint::winit_030::winit::dpi::LogicalSize;
use slint::{ComponentHandle, Timer};

use crate::app::App;
use crate::platform;

pub fn requested() -> bool {
    value("--selftest").is_some()
}

pub fn has(flag: &str) -> bool {
    std::env::args().any(|a| a == flag)
}

pub fn value(flag: &str) -> Option<String> {
    std::env::args().skip_while(|a| a != flag).nth(1)
}

fn number(flag: &str, otherwise: f64) -> f64 {
    value(flag).and_then(|v| v.parse().ok()).unwrap_or(otherwise)
}

/// Starts the one asked for, if any, and leaves with its answer.
pub fn run(app: &Rc<App>) {
    let Some(name) = value("--selftest") else { return };
    refuse_the_real_library(app);
    give_up_after(number("--limit", if name == "timing" { 0.0 } else { 110.0 }));
    // Using the Mac mid-run must not pause the reader; only the focus test wants that.
    app.model.borrow_mut().ignores_focus = name != "focus";
    // Timed from the very start, before anything here gets in the way.
    if name == "launch" {
        return grid::launch(app);
    }
    let app = app.clone();
    let _ = slint::spawn_local(async move {
        // A window that can't resize isn't tiled, so tests are always this size.
        let size = LogicalSize::new(number("--width", 960.0), number("--height", 600.0));
        app.ui.window().with_winit_window(|window| {
            window.set_resizable(false);
            let _ = window.request_inner_size(size);
        });
        wait(0.6).await;
        let now = app.ui.window().size().to_logical(app.ui.window().scale_factor());
        if (f64::from(now.width) - size.width).abs() > 1.0 || (f64::from(now.height) - size.height).abs() > 1.0 {
            println!("the window is {} by {}, not {} by {}", now.width, now.height, size.width, size.height);
        }
        let ok = match name.as_str() {
            "timing" => timing::run(&app).await,
            "anchor" => anchor::run(&app).await,
            "look" => look::run(&app).await,
            "keys" => keys::run(&app).await,
            "chapters" => chapters::run(&app).await,
            "resume" => resume::run(&app).await,
            "blink" => marks::blink(&app).await,
            "cards" => marks::cards(&app).await,
            "nodoff" => marks::nodoff(&app).await,
            "chapterend" => marks::chapterend(&app).await,
            "minimap" => minimap::run(&app).await,
            "library" => grid::library(&app).await,
            "import" => books::import(&app).await,
            "delete" => books::delete(&app).await,
            "reset" => books::reset(&app).await,
            "menu" => books::menu(&app).await,
            "watch" => books::watch(&app).await,
            "safety" => safety::run(&app).await,
            "damage" => safety::damage(&app).await,
            "settings" => settings::run(&app).await,
            "motion" => motion::run(&app).await,
            _ => {
                println!("unknown self-test {name}");
                false
            }
        };
        end(&name, ok);
    });
}

fn end(name: &str, ok: bool) {
    println!("{} {name}", if ok { "PASS" } else { "FAIL" });
    if !ok {
        std::process::exit(1);
    }
    let _ = slint::quit_event_loop();
}

/// These tests write, delete and reset, so never where someone's books are.
fn refuse_the_real_library(app: &App) {
    let real = asteria_shell::folders::data("Asteria");
    let library = app.library();
    if [library.root(), library.books_folder()].iter().any(|folder| asteria_core::Library::is_inside(folder, &real)) {
        eprintln!("A self-test never runs on the real library.");
        std::process::exit(2);
    }
}

/// A test stuck in a loop would outlast any limit of its own, so this one is on a thread.
fn give_up_after(seconds: f64) {
    if seconds > 0.0 {
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_secs_f64(seconds));
            println!("  FAIL still running after {seconds} s\nFAIL");
            std::process::exit(1);
        });
    }
}

/// Slint's timers carry on whatever else is happening.
pub fn wait(seconds: f64) -> impl Future<Output = ()> {
    #[derive(Default)]
    struct Shared(bool, Option<Waker>);
    let shared = Rc::new(RefCell::new(Shared::default()));
    let (timer, set) = (Timer::default(), shared.clone());
    timer.start(slint::TimerMode::SingleShot, Duration::from_secs_f64(seconds), move || {
        let mut shared = set.borrow_mut();
        shared.0 = true;
        if let Some(waker) = shared.1.take() {
            waker.wake();
        }
    });
    std::future::poll_fn(move |context| {
        let _keep = &timer;
        let mut shared = shared.borrow_mut();
        if shared.0 {
            return Poll::Ready(());
        }
        shared.1 = Some(context.waker().clone());
        Poll::Pending
    })
}

pub async fn until(limit: f64, done: impl Fn() -> bool) -> bool {
    let end = platform::now() + limit;
    while !done() {
        if platform::now() > end {
            return false;
        }
        wait(0.005).await;
    }
    true
}

pub fn open_book(app: &Rc<App>) -> bool {
    let wanted = value("--book").unwrap_or_default();
    let found = app.model.borrow().books.iter().find(|b| b.id.starts_with(&wanted)).cloned();
    let Some(book) = found else {
        println!("no book {wanted}");
        return false;
    };
    app.model.borrow_mut().open(book);
    app.refresh();
    app.model.borrow().reader.is_some()
}

pub fn press(app: &App, code: u16, typed: &str) {
    send(app, true, code, typed);
    send(app, false, code, typed);
}

pub fn send(app: &App, down: bool, code: u16, typed: &str) {
    app.ui.window().with_winit_window(|window| platform::post_key(window, down, code, typed, false));
}
