//! The app. `model` is what it does, with no window in sight; `app` joins it to the window.

pub mod app;
pub mod chapters;
pub mod covers;
pub mod importer;
pub mod key;
pub mod map;
pub mod model;
pub mod over;
pub mod page;
pub mod peek;
pub mod platform;
pub mod screen;
pub mod selftest;
pub mod settings;
pub mod shelf;
pub mod single;
pub mod watcher;
pub mod wording;

pub mod ui {
    slint::include_modules!();
}
