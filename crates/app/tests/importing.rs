//! The queue of imports, against the real compiler.

mod common;

use std::path::PathBuf;
use std::sync::Arc;

use asteria_app::importer::{Importer, News, State};
use asteria_app::platform;
use asteria_core::Library;
use common::{Home, epub, tool, until};

fn importer(home: &Home) -> Importer {
    Importer::new(tool(), &home.0, Arc::new(|| {}))
}

/// Polls until the importer has nothing running and nothing waiting; every book that landed.
fn finish(importer: &mut Importer) -> Vec<String> {
    let mut landed = Vec::new();
    until("the imports to end", || {
        let News { landed: more, .. } = importer.poll(platform::now());
        landed.extend(more);
        !importer.busy() && !importer.jobs.iter().any(|j| matches!(j.state, State::Waiting | State::Working(_)))
    });
    landed
}

fn books(home: &Home) -> Vec<String> {
    Library::new(&home.0).books().into_iter().map(|b| b.title).collect()
}

fn made(home: &Home, name: &str, title: &str) -> PathBuf {
    let file = home.0.join(name);
    epub(&file, title, 2, 60);
    file
}

#[test]
fn books_are_added_one_after_another() {
    let home = Home::new();
    let mut importer = importer(&home);
    let files = [made(&home, "one.epub", "One"), made(&home, "two.EPUB", "Two")];
    importer.add(files, false, false);
    assert_eq!(importer.jobs[1].state, State::Waiting);
    assert_eq!(finish(&mut importer).len(), 2);
    assert!(importer.jobs.iter().all(|j| j.state == State::Done), "{:?}", importer.jobs);
    assert_eq!(importer.jobs[0].name(), "One");
    assert_eq!(books(&home).len(), 2);
    // "Added" goes away by itself, four seconds later.
    let due = importer.due().expect("a time to go");
    importer.poll(due - 0.1);
    assert_eq!(importer.jobs.len(), 2);
    importer.poll(due + 1.0);
    assert!(importer.jobs.is_empty() && importer.due().is_none());
}

#[test]
fn a_file_that_cant_be_read_says_why() {
    let home = Home::new();
    let mut importer = importer(&home);
    let bad = home.0.join("bad.epub");
    std::fs::write(&bad, "not a zip").unwrap();
    importer.add([home.0.join("notes.txt"), bad, home.0.join("missing.epub")], false, false);
    assert_eq!(importer.jobs[0].state, State::Failed("This isn't an EPUB.".into()));
    finish(&mut importer);
    for job in &importer.jobs {
        let State::Failed(why) = &job.state else { panic!("{job:?}") };
        assert!(!why.is_empty() && !why.contains("unexpectedly"), "{why}");
        assert!(job.needs_you());
    }
    let ids: Vec<u64> = importer.jobs.iter().map(|j| j.id).collect();
    ids.into_iter().for_each(|id| importer.dismiss(id));
    assert!(importer.jobs.is_empty());
}

#[test]
fn a_book_thats_already_there_asks() {
    let home = Home::new();
    let mut importer = importer(&home);
    let file = made(&home, "one.epub", "One");
    importer.add([file.clone()], false, false);
    finish(&mut importer);
    importer.add([file.clone(), file.clone()], false, false);
    assert!(finish(&mut importer).is_empty());
    assert_eq!(importer.jobs.iter().filter(|j| j.state == State::Asking).count(), 2);
    assert_eq!(importer.unfinished_by_hand(), 2);
    importer.replace_all();
    assert_eq!(finish(&mut importer).len(), 2);
    // Asked for on purpose, it doesn't ask.
    importer.add([file], true, false);
    assert_eq!(finish(&mut importer).len(), 1);
    assert_eq!(books(&home), ["One"]);
}

#[test]
fn cancelling_leaves_nothing_behind_and_goes_on() {
    let home = Home::new();
    let mut importer = importer(&home);
    let big = home.0.join("big.epub");
    epub(&big, "Big", 40, 20_000);
    importer.add([big, made(&home, "one.epub", "One")], false, false);
    let process = importer.process().expect("it's running");
    until("it to name the book", || {
        importer.poll(platform::now());
        importer.jobs[0].book.is_some()
    });
    importer.cancel(importer.jobs[0].id);
    // SAFETY: signal 0 only asks whether the process is there.
    assert_ne!(unsafe { libc::kill(process as i32, 0) }, 0, "the compiler is gone");
    assert_eq!(finish(&mut importer).len(), 1);
    until("the leftovers to go", || std::fs::read_dir(home.0.join("books")).unwrap().count() == 1);
    assert_eq!(books(&home), ["One"]);
}

#[test]
fn deleting_a_book_ends_its_imports() {
    let home = Home::new();
    let mut importer = importer(&home);
    let (one, two) = (made(&home, "one.epub", "One"), made(&home, "two.epub", "Two"));
    importer.add([one.clone(), two, one.clone()], false, false);
    assert!(importer.unnamed(), "it could be any of them until it says");
    importer.stop_book("nothing", Some(&one));
    assert_eq!(importer.jobs.len(), 1, "the running one and the queued one are both of that file");
    finish(&mut importer);
    assert_eq!(books(&home), ["Two"]);
}

/// A changed library folder mid-import once put books in the old one, with a row saying "Added".
#[test]
fn a_new_library_folder_gets_the_books_still_on_their_way() {
    let home = Home::new();
    let mut importer = importer(&home);
    let big = home.0.join("big.epub");
    epub(&big, "Big", 30, 10_000);
    importer.add([big, made(&home, "one.epub", "One")], false, false);
    importer.hold();
    assert!(!importer.busy());
    let other = home.0.join("elsewhere");
    std::fs::create_dir_all(&other).unwrap();
    let mut library = Library::new(&home.0);
    library.open_settings();
    library.set_books_folder(Some(&other)).unwrap();
    importer.go();
    assert_eq!(finish(&mut importer).len(), 2);
    assert!(std::fs::read_dir(home.0.join("books")).map_or(true, |mut d| d.next().is_none()), "nothing in the old folder");
    assert_eq!(library.books().len(), 2);
}

#[test]
fn a_missing_library_folder_is_said_and_not_made_again() {
    let home = Home::new();
    let gone = home.0.join("gone");
    std::fs::create_dir_all(&gone).unwrap();
    let mut library = Library::new(&home.0);
    library.open_settings();
    library.set_books_folder(Some(&gone)).unwrap();
    std::fs::remove_dir(&gone).unwrap();
    let mut importer = importer(&home);
    importer.add([made(&home, "one.epub", "One")], false, false);
    finish(&mut importer);
    let State::Failed(why) = &importer.jobs[0].state else { panic!("{:?}", importer.jobs) };
    assert!(!why.contains("unexpectedly"), "{why}");
    assert!(!gone.exists());
}

#[test]
fn quitting_ends_the_compiler() {
    let home = Home::new();
    let mut importer = importer(&home);
    let big = home.0.join("big.epub");
    epub(&big, "Big", 40, 20_000);
    importer.add([big], false, true);
    assert_eq!(importer.unfinished_by_hand(), 0, "the watched folder brings it back");
    let process = importer.process().unwrap();
    importer.stop_all();
    // SAFETY: signal 0 only asks whether the process is there.
    assert_ne!(unsafe { libc::kill(process as i32, 0) }, 0);
    assert!(importer.jobs[0].unfinished(), "so it isn't marked as seen");
}

#[test]
fn a_compiler_that_isnt_there_says_so() {
    let home = Home::new();
    let mut importer = Importer::new(home.0.join("nothing"), &home.0, Arc::new(|| {}));
    importer.add([made(&home, "one.epub", "One")], false, false);
    assert_eq!(importer.jobs[0].state, State::Failed("The importer couldn't start.".into()));
}
