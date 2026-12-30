//! The watched folder, with real files, and covers off the main thread.

mod common;

use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};

use asteria_app::covers::{Cover, Covers};
use asteria_app::platform;
use asteria_app::watcher::Watcher;
use common::{Home, until};

/// Everything new within a few looks.
fn new_files(watcher: &mut Watcher, count: usize) -> Vec<String> {
    let mut found = Vec::new();
    until("the new files", || {
        found.extend(watcher.poll(platform::now(), || true).new.iter().map(|f| f.file_name().unwrap().to_string_lossy().into_owned()));
        found.len() >= count
    });
    found.sort();
    found
}

#[test]
fn a_new_file_is_handed_over_once() {
    let home = Home::new();
    std::fs::write(home.0.join("old.epub"), "old").unwrap();
    let mut watcher = Watcher::new(&home.0, Default::default(), true, Arc::new(|| {}));
    until("the first look", || watcher.poll(platform::now(), || true).seen);
    std::fs::write(home.0.join("new.epub"), "new").unwrap();
    std::fs::write(home.0.join("notes.txt"), "no").unwrap();
    assert_eq!(new_files(&mut watcher, 1), ["new.epub"], "what was there when it was switched on isn't new");
    watcher.refresh();
    std::thread::sleep(std::time::Duration::from_millis(1300));
    assert_eq!(watcher.poll(platform::now(), || true).new.len(), 0);
}

#[test]
fn files_that_came_while_it_was_closed_are_found() {
    let home = Home::new();
    std::fs::write(home.0.join("a.epub"), "a").unwrap();
    let mut watcher = Watcher::new(&home.0, Default::default(), false, Arc::new(|| {}));
    assert_eq!(new_files(&mut watcher, 1), ["a.epub"]);
}

#[test]
fn a_file_still_being_copied_waits_until_its_whole() {
    let home = Home::new();
    let file = home.0.join("slow.epub");
    std::fs::write(&file, "1").unwrap();
    let mut watcher = Watcher::new(&home.0, Default::default(), false, Arc::new(|| {}));
    for i in 0..15 {
        std::fs::write(&file, "x".repeat(i + 2)).unwrap();
        std::thread::sleep(std::time::Duration::from_millis(100));
        assert!(watcher.poll(platform::now(), || true).new.is_empty(), "it's still growing");
    }
    assert_eq!(new_files(&mut watcher, 1), ["slow.epub"]);
}

#[test]
fn a_folder_thats_gone_is_said_and_found_again() {
    let home = Home::new();
    let folder = home.0.join("watched");
    std::fs::create_dir(&folder).unwrap();
    let mut watcher = Watcher::new(&folder, Default::default(), true, Arc::new(|| {}));
    until("the first look", || watcher.poll(platform::now(), || true).there == Some(true));
    std::fs::remove_dir(&folder).unwrap();
    until("it to be missed", || watcher.poll(platform::now(), || true).there == Some(false));
    // The app looks again when it comes forward.
    std::fs::create_dir(&folder).unwrap();
    watcher.refresh();
    until("it to be back", || watcher.poll(platform::now(), || true).there == Some(true));
    std::fs::write(folder.join("a.epub"), "a").unwrap();
    assert_eq!(new_files(&mut watcher, 1), ["a.epub"]);
}

#[test]
fn files_wait_while_the_library_cant_take_them() {
    let home = Home::new();
    std::fs::write(home.0.join("a.epub"), "a").unwrap();
    let mut watcher = Watcher::new(&home.0, Default::default(), false, Arc::new(|| {}));
    until("a look", || watcher.poll(platform::now(), || false).there.is_some());
    assert!(watcher.seen().is_empty());
    let due = watcher.due().expect("it asks again");
    assert!(due > platform::now() + 3.0);
    watcher.poll(due, || true);
    assert_eq!(new_files(&mut watcher, 1), ["a.epub"]);
}

#[test]
fn a_cover_is_read_once_until_it_changes() {
    let home = Home::new();
    let woken = Arc::new(AtomicUsize::new(0));
    let count = woken.clone();
    let mut covers = Covers::new(Arc::new(move || { count.fetch_add(1, Ordering::Relaxed); }));
    let file = home.0.join("cover.jpg");
    image::RgbImage::from_pixel(300, 450, image::Rgb([200, 10, 10])).save(&file).unwrap();
    let files = vec![("a".to_owned(), file.clone()), ("b".to_owned(), home.0.join("none.jpg"))];
    assert!(matches!(covers.of("a"), Cover::Unknown));
    covers.load(files.clone(), 2.0);
    until("both", || {
        covers.poll();
        !matches!(covers.of("a"), Cover::Unknown) && !matches!(covers.of("b"), Cover::Unknown)
    });
    assert!(matches!(covers.of("a"), Cover::Ready(_)) && matches!(covers.of("b"), Cover::None));
    assert!(woken.load(Ordering::Relaxed) > 0);
    let decodes = covers.decodes;
    covers.load(files, 2.0);
    std::thread::sleep(std::time::Duration::from_millis(200));
    covers.poll();
    assert_eq!(covers.decodes, decodes, "the same picture isn't read again");
}
