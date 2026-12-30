//! Import, delete, reset, the book menu and the watched folder, through the app's own functions and its question sheet.
//! Made-up books only; one that goes to the Trash is removed from it again, and nothing else.

use std::cell::RefCell;
use std::path::{Path, PathBuf};
use std::rc::Rc;

use asteria_core::BookInfo;
use slint::ComponentHandle;

use super::harness::*;
use super::{until, value, wait};
use crate::app::App;
use crate::importer::State;
use crate::platform::Choose;
use crate::ui::Shelf;

thread_local! {
    /// What the next file chooser answers.
    static ANSWER: RefCell<Vec<PathBuf>> = const { RefCell::new(Vec::new()) };
}

fn stand_in(app: &App, with: Vec<PathBuf>) {
    ANSWER.set(with);
    app.stand_in.set(Some(|_: Choose| ANSWER.with_borrow(Clone::clone)));
}

fn titles(t: &T) -> Vec<String> {
    t.app.model.borrow().books.iter().map(|b| b.title.clone()).collect()
}

fn book(t: &T, title: &str) -> Option<BookInfo> {
    t.app.model.borrow().books.iter().find(|b| b.title == title).cloned()
}

async fn listed(t: &T, title: &str) -> bool {
    until(20.0, || titles(t).iter().any(|b| b == title)).await
}

pub async fn import(app: &Rc<App>) -> bool {
    let t = T::new(app);
    let folder = scratch(&t, "import");
    let one = epub(&folder, "one", "Selftest One", 2, 6, false);
    let two = epub(&folder, "two", "Selftest Two", 2, 6, false);
    app.importer.borrow_mut().done_seconds = 1.0;
    t.check("an empty library", t.books().is_empty());

    stand_in(app, vec![one.clone(), two.clone()]);
    t.command((31, "o")).await;
    t.check("⌘O and two files: both come in", listed(&t, "Selftest One").await && listed(&t, "Selftest Two").await && settled(&t).await);
    t.check("their rows say Added, then go", until(5.0, || t.jobs().is_empty()).await);
    let pack = app.library().pack_folder(&book(&t, "Selftest One").map(|b| b.id).unwrap_or_default());
    t.check("the pack is in the library", pack.join("book.json").is_file());

    stand_in(app, vec![one.clone(), two.clone()]);
    t.check("the Import button asks too", t.press("Import").await);
    settled(&t).await;
    wait(0.3).await;
    t.check(format!("books already there ask: {:?}", t.jobs().iter().map(|j| j.state.clone()).collect::<Vec<_>>()), t.jobs().len() == 2 && t.jobs().iter().all(|j| j.state == State::Asking));
    t.check("Cancel turns one down", t.press("Cancel").await && until(2.0, || t.jobs().len() == 1).await);
    t.check("Replace takes the other", t.press("Replace").await && settled(&t).await && until(5.0, || t.jobs().is_empty()).await);
    t.check("and there are still two books", t.books().len() == 2);
    stand_in(app, vec![one.clone(), two.clone()]);
    t.command((31, "o")).await;
    settled(&t).await;
    wait(0.3).await;
    t.check("Replace All takes both", t.press("Replace All").await && settled(&t).await && until(5.0, || t.jobs().is_empty()).await && t.books().len() == 2);

    let bad = folder.join("bad.epub");
    std::fs::write(&bad, "not a zip").unwrap();
    let note = folder.join("notes.txt");
    std::fs::write(&note, "hello").unwrap();
    stand_in(app, vec![note, bad]);
    t.command((31, "o")).await;
    settled(&t).await;
    wait(0.3).await;
    let reasons: Vec<String> = t.jobs().iter().filter_map(|j| if let State::Failed(why) = &j.state { Some(why.clone()) } else { None }).collect();
    t.check(format!("files that can't be read say why: {reasons:?}"), reasons.len() == 2 && reasons.iter().all(|r| !r.is_empty() && !r.contains("unexpectedly")));
    let closed = t.press("Close").await && t.press("Close").await;
    t.check("and their rows close", closed && until(2.0, || t.jobs().is_empty()).await);

    // While reading, nothing is imported by ⌘O.
    let id = t.books()[0].clone();
    t.open_id(&id).await;
    stand_in(app, vec![one]);
    t.command((31, "o")).await;
    wait(0.3).await;
    t.check("⌘O does nothing while reading", t.jobs().is_empty());
    app.stand_in.set(None);
    t.close();
    wait(0.6).await;

    // Quitting with books still on their way asks first, and Return keeps them.
    let big: Vec<PathBuf> = (1..=3).map(|i| epub(&folder, &format!("big{i}"), &format!("Selftest Big {i}"), 150, 200, false)).collect();
    stand_in(app, big);
    t.command((31, "o")).await;
    until(2.0, || app.importer.borrow().busy()).await;
    app.quit();
    wait(0.2).await;
    t.check(format!("quitting mid-import asks: {}", t.asks()), t.asking() && t.asks() == "Quit Asteria?");
    t.key(RIGHT).await;
    t.check("other keys leave the question up", t.asking());
    t.key(RETURN).await;
    wait(0.2).await;
    t.check("Return is Keep Importing", !t.asking() && app.importer.borrow().unfinished_by_hand() > 0);
    app.quit();
    wait(0.2).await;
    t.key(ESC).await;
    t.check("Esc keeps going too", !t.asking());
    t.check("and all three arrive", listed(&t, "Selftest Big 3").await && settled(&t).await);
    t.ok()
}

/// Removes a made-up pack from the Trash, after making sure that's what it is.
fn empty_from_trash(t: &T, id: &str, title: &str) {
    let Some(at) = t.app.trashed.borrow().clone() else {
        t.check("the app says where it went", false);
        return;
    };
    let about = std::fs::read_to_string(at.join("book.json")).unwrap_or_default();
    let mine = title.starts_with("Selftest ") && about.contains(&format!("\"id\":\"{id}\"")) && about.contains(&format!("\"title\":\"{title}\""));
    if t.check("what's at that path in the Trash is this test's own made-up pack", mine) {
        t.check("and it's removed from there", std::fs::remove_dir_all(&at).is_ok());
    }
}

pub async fn delete(app: &Rc<App>) -> bool {
    let t = T::new(app);
    let folder = scratch(&t, "delete");
    let ids = [format!("selftest-del-{}-a", std::process::id()), format!("selftest-del-{}-b", std::process::id())];
    shelve(&t, &[(&ids[0], 2), (&ids[1], 2)], 2, 20);
    // A place to keep, and an EPUB that must stay.
    let kept = folder.join("kept.epub");
    std::fs::write(&kept, "kept").unwrap();
    t.open_id(&ids[1]).await;
    t.jump(1, 5);
    t.key(J).await;
    t.close();
    wait(0.6).await;

    let title = |id: &str| format!("Selftest {id}");
    app.model.borrow_mut().selected = 0;
    app.refresh();
    let first = t.books()[0].clone();
    t.command((51, "\u{8}")).await;
    t.check(format!("delete asks: {}", t.asks()), t.asking() && t.asks() == format!("Move “{}” to the Trash?", title(&first)));
    for key in [RIGHT, SPACE, L, B] {
        t.key(key).await;
    }
    t.check("other keys do nothing", t.asking() && !t.open() && app.model.borrow().selected == 0);
    t.key(ESC).await;
    t.check("Esc cancels, and the book stays", !t.asking() && t.books().contains(&first) && app.library().pack_folder(&first).is_dir());
    t.command((51, "\u{8}")).await;
    t.check("a click on Cancel keeps it too", t.press("Cancel").await && !t.asking() && t.books().contains(&first));

    app.delete_target();
    wait(0.2).await;
    t.key(RETURN).await;
    t.check("Return moves it to the Trash", until(10.0, || !t.books().contains(&first)).await && !app.library().pack_folder(&first).exists());
    wait(0.3).await;
    t.check("its reading place is kept", app.library().load_progress().places.contains_key(&first));
    t.check("and no other file went", kept.is_file() && t.books().len() == 1);
    empty_from_trash(&t, &first, &title(&first));

    // The open book: closed first, then moved.
    *app.trashed.borrow_mut() = None;
    let other = t.books()[0].clone();
    t.open_id(&other).await;
    t.command((51, "\u{8}")).await;
    t.check("⌘⌫ while reading asks about the open book", t.asking() && t.asks().contains(&title(&other)));
    t.check("and the click on Move to Trash does it", t.press("Move to Trash").await && until(10.0, || app.trashed.borrow().is_some()).await);
    wait(0.5).await;
    t.check("the book was closed, and the library is empty", !t.open() && t.books().is_empty());
    empty_from_trash(&t, &other, &title(&other));
    t.ok()
}

fn place(t: &T, id: &str) -> Option<(i64, f64, f64)> {
    t.app.model.borrow().progress.places.get(id).map(|p| (i64::from(p.position.chapter as i32), p.fraction, p.wpm.unwrap_or(0) as f64))
}

pub async fn reset(app: &Rc<App>) -> bool {
    let t = T::new(app);
    shelve(&t, &[("a", 4)], 2, 20);
    t.open_id("a").await;
    t.jump(2, 15);
    t.key(RIGHT).await;
    t.key(J).await;
    t.close();
    wait(0.6).await;
    let book = app.model.borrow().books[0].clone();
    let before = place(&t, "a");
    app.confirm_reset(&book);
    wait(0.2).await;
    t.check(format!("Reset Book asks: {}", t.asks()), t.asking() && t.asks() == "Go back to the start of “Selftest a”?");
    t.key(SPACE).await;
    t.check("Space doesn't answer it", t.asking());
    t.key(ESC).await;
    t.check("Esc keeps the place", !t.asking() && place(&t, "a") == before);
    app.confirm_reset(&book);
    wait(0.2).await;
    app.model.borrow_mut().reset_chapter(&book);
    t.check("(reset chapter) goes to the chapter's start and keeps the speed", place(&t, "a").is_some_and(|p| p.0 == 2 && Some(p.2) == before.map(|b| b.2)));
    t.key(RETURN).await;
    t.check("Return resets the book", !t.asking() && place(&t, "a").is_some_and(|p| p.0 == 0 && p.1 == 0.0));
    t.check("saved", app.library().load_progress().places.get("a").is_some_and(|p| p.fraction == 0.0 && p.position.chapter == 0));
    t.ok()
}

pub async fn menu(app: &Rc<App>) -> bool {
    let t = T::new(app);
    let folder = scratch(&t, "menu");
    let one = epub(&folder, "one", "Selftest Menu", 3, 40, false);
    stand_in(app, vec![one.clone()]);
    t.command((31, "o")).await;
    listed(&t, "Selftest Menu").await;
    app.stand_in.set(None);
    shelve(&t, &[("z", 2)], 2, 20);
    until(5.0, || app.importer.borrow().jobs.is_empty()).await;
    let shelf = app.ui.global::<Shelf>();
    // Right-click's own first step: pick the book under the pointer and fill its menu. The menu itself is the system's.
    let menu_for = |title: &str| {
        let i = app.model.borrow().books.iter().position(|b| b.title == title)?;
        let [x, y, w, h] = app.shelf.borrow().cover_in_window(i, &app.ui)?;
        let to = app.ui.global::<Shelf>();
        Some(shelf.invoke_menu_for(x - to.get_grid_x() + w / 2.0, y - to.get_grid_y() - to.get_scroll() + h / 2.0))
    };
    wait(0.3).await;
    t.check("a new book's menu fills", menu_for("Selftest Menu") == Some(true));
    t.check(format!("with its EPUB: {} / {}", shelf.get_open_with(), shelf.get_reimport()), shelf.get_has_original() && shelf.get_open_with() == "Open With" && shelf.get_reimport() == "Re-import");
    t.check(format!("and nothing to reset: {}", shelf.get_reset_chapter()), !shelf.get_started() && shelf.get_reset_chapter() == "Reset Chapter Progress (not started)");
    t.check("a book with no EPUB says why it can't be opened with anything", menu_for("Selftest z") == Some(true) && !shelf.get_has_original()
        && shelf.get_open_with() == "Open With (import this book again to link its EPUB)" && shelf.get_reimport() == "Re-import…");

    // Started: both resets.
    let id = book(&t, "Selftest Menu").map(|b| b.id).unwrap_or_default();
    t.open_id(&id).await;
    t.jump(2, 30);
    t.key(J).await;
    t.close();
    wait(0.6).await;
    menu_for("Selftest Menu");
    t.check("once started, it can be reset", shelf.get_started() && shelf.get_reset_chapter() == "Reset Chapter Progress" && shelf.get_reset_book() == "Reset Book Progress…");
    shelf.invoke_chapter_reset();
    wait(0.2).await;
    t.check("Reset Chapter Progress", place(&t, &id).is_some_and(|p| p.0 == 2) && app.library().load_progress().places.get(&id).is_some_and(|p| p.position.paragraph == 0));
    shelf.invoke_book_reset();
    wait(0.2).await;
    t.check("Reset Book Progress asks", t.asking());
    t.key(RETURN).await;
    t.check("and resets", place(&t, &id).is_some_and(|p| p.0 == 0 && p.1 == 0.0));

    menu_for("Selftest Menu");
    shelf.invoke_reimported();
    t.check("Re-import imports it again without asking", until(2.0, || !app.importer.borrow().jobs.is_empty()).await && settled(&t).await && !t.jobs().iter().any(|j| j.state == State::Asking));
    std::fs::rename(&one, folder.join("moved.epub")).unwrap();
    menu_for("Selftest Menu");
    t.check(format!("a moved EPUB says so: {}", shelf.get_open_with()), shelf.get_open_with() == "Open With (the original EPUB has moved)" && shelf.get_reimport() == "Re-import…");
    menu_for("Selftest z");
    shelf.invoke_deleted();
    wait(0.2).await;
    t.check("Delete… asks", t.asking() && t.asks() == "Move “Selftest z” to the Trash?");
    t.key(ESC).await;
    t.ok()
}

fn copy(from: &Path, to: &Path) {
    std::fs::copy(from, to).unwrap();
}

pub async fn watch(app: &Rc<App>) -> bool {
    let t = T::new(app);
    app.importer.borrow_mut().done_seconds = 0.5;
    let base = scratch(&t, "closed");
    let phase = value("--phase");
    if phase.as_deref() == Some("arm") {
        let folder = base.join("Drop Here");
        std::fs::create_dir_all(&folder).unwrap();
        epub(&folder, "Watch Before", "Selftest Watch Before", 2, 6, false);
        epub(&base, "Watch Closed", "Selftest Watch Closed", 2, 6, false);
        app.model.borrow_mut().use_watched_folder(&folder, true);
        app.refresh();
        wait(1.5).await;
        t.check("armed, and what was there is seen, not imported", app.model.borrow().settings().seen.len() == 1 && t.books().is_empty());
        for i in 1..=5 {
            let name = format!("Watch Quit {i}");
            let file = epub(&base, &name, &format!("Selftest {name}"), 150, 200, false);
            copy(&file, &folder.join(format!("{name}.epub")));
        }
        t.check("five files are handed over", until(15.0, || t.jobs().len() == 5).await);
        let open: Vec<String> = t.jobs().iter().filter(|j| j.unfinished()).map(|j| j.file.file_name().unwrap().to_string_lossy().into_owned()).collect();
        let seen = app.library().settings().seen;
        t.check(format!("quitting with {} unfinished, none saved as seen", open.len()), open.len() >= 3 && open.iter().all(|f| !seen.contains_key(f)));
        app.quit();
        return t.ok();
    }
    if phase.as_deref() == Some("pick") {
        let all = || titles(&t).len() == 6;
        t.check("the launch picks up the file added while closed, and the five a quit cut short", until(60.0, all).await);
        settled(&t).await;
        wait(2.5).await;
        t.check(format!("not the one that was there before: {:?}", titles(&t)), all() && !titles(&t).contains(&"Selftest Watch Before".into()));
        t.check("now they're all seen", app.library().settings().seen.len() == 7);
        return t.ok();
    }

    let folder = scratch(&t, "watch");
    let watched = folder.join("Drop Here");
    std::fs::create_dir_all(&watched).unwrap();
    let existing = epub(&folder, "existing", "Selftest Existing", 2, 6, false);
    let fresh = epub(&folder, "fresh", "Selftest Fresh", 2, 6, false);
    copy(&existing, &watched.join("existing.epub"));
    stand_in(app, vec![watched.clone()]);
    app.choose_watched_folder(true);
    app.refresh();
    app.stand_in.set(None);
    t.check("choosing a folder switches watching on", app.model.borrow().settings().watching && app.watcher.borrow().is_some());
    wait(3.0).await;
    t.check("what was already there is ignored", t.books().is_empty() && t.jobs().is_empty() && app.library().settings().seen.contains_key("existing.epub"));
    copy(&fresh, &watched.join("fresh.epub"));
    t.check("a new file is imported", listed(&t, "Selftest Fresh").await && settled(&t).await);
    wait(3.0).await;
    t.check("once", t.books().len() == 1 && t.jobs().is_empty());
    std::fs::rename(&watched, folder.join("Moved Away")).unwrap();
    t.check("a folder that's gone is said", until(10.0, || app.model.borrow().watch_missing).await);
    std::fs::rename(folder.join("Moved Away"), &watched).unwrap();
    // The app looks again when it comes forward.
    if let Some(watcher) = &mut *app.watcher.borrow_mut() {
        watcher.refresh();
    }
    t.check("and found again", until(10.0, || !app.model.borrow().watch_missing).await);
    stand_in(app, vec![app.library().books_folder().to_path_buf()]);
    app.choose_watched_folder(false);
    app.stand_in.set(None);
    t.check(format!("the library folder is refused: {:?}", app.model.borrow().watch_problem), app.model.borrow().watch_problem.as_deref() == Some("That's your library folder. Choose another one."));
    t.ok()
}
