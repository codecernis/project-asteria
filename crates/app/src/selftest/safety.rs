//! The faults of earlier reviews: a second copy, a book replaced while it's open, the library folder changed, missing or
//! read-only, damaged files, a title as long as a novel.

use std::process::{Command, Stdio};
use std::rc::Rc;

use asteria_core::Access;
use slint::winit_030::WinitWindowAccessor;
use slint::winit_030::winit::dpi::LogicalSize;
use slint::{ComponentHandle, Model as _};

use super::harness::*;
use super::{until, value, wait};
use crate::app::App;
use crate::platform;
use crate::ui::{Over, Shelf};

pub async fn run(app: &Rc<App>) -> bool {
    let t = T::new(app);
    let folder = scratch(&t, "safety");
    app.importer.borrow_mut().done_seconds = 0.3;
    let add = async |file: std::path::PathBuf, replace: bool| {
        app.importer.borrow_mut().add([file], replace, false);
        app.refresh();
        let done = settled(&t).await;
        until(3.0, || !app.importer.borrow().jobs.iter().any(|j| j.state == crate::importer::State::Done)).await;
        done
    };

    // Two copies on one library
    let second = std::cell::RefCell::new(Command::new(std::env::current_exe().unwrap()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn().unwrap());
    let left = until(10.0, || matches!(second.borrow_mut().try_wait(), Ok(Some(_)))).await;
    let mut second = second.into_inner();
    if !left {
        let _ = second.kill();
    }
    let out = second.wait_with_output().unwrap();
    let said = String::from_utf8_lossy(&out.stdout);
    t.check(format!("a second copy on this library says so and quits: {:?}", said.trim()), left && out.status.success() && said.contains("already open"));

    // The text under the word keeps clear of the guide line, on the first book ever opened.
    add(epub(&folder, "safety", "Selftest Safety", 2, 40, false), false).await;
    let Some(book) = app.model.borrow().books.first().cloned() else { return t.check("a book to read", false) };
    t.open_id(&book.id).await;
    let to = t.reading();
    let gap = to.get_peek_y() - (to.get_centre_y() + to.get_reach());
    t.check(format!("the text under the word starts {gap:.0} pt below the guide line"), to.get_peek_shown() && gap >= 5.0);
    // A small window keeps the current paragraph.
    let resize = |w: f64, h: f64| {
        app.ui.window().with_winit_window(|window| {
            let _ = window.request_inner_size(LogicalSize::new(w, h));
        });
    };
    t.jump(1, 60);
    resize(640.0, 440.0);
    wait(0.6).await;
    let word = t.word();
    t.check(format!("at 640 by 440 the paused text still holds the word {word:?}"), t.size() == (640.0, 440.0) && to.get_peek_shown() && to.get_peek_text().contains(&word));
    let gap = to.get_peek_y() - (to.get_centre_y() + to.get_reach());
    t.check(format!("and keeps clear of the line: {gap:.0} pt"), gap >= 5.0);
    resize(960.0, 600.0);
    wait(0.6).await;

    // A later edition replaces the book that is open: the strip and the page view are the new text's.
    t.jump(1, 60);
    let was = app.model.borrow().reader.as_ref().map_or(0, |r| r.chapter().tokens.len());
    t.down(M);
    wait(0.6).await;
    t.check("(the page view is up)", app.ui.global::<Over>().get_page_shown());
    add(epub(&folder, "safety2", "Selftest Safety", 2, 80, false), true).await;
    wait(0.3).await;
    let now = app.model.borrow().reader.as_ref().map_or(0, |r| r.chapter().tokens.len());
    t.check(format!("the open book is the new edition: {was} words, then {now}"), now > was + 50);
    let same = app.model.borrow().reader.as_ref().is_some_and(|r| app.screen.borrow_mut().map().is_some_and(|m| Rc::ptr_eq(m.chapter(), r.chapter())));
    t.check("and the strip shows it", same);
    t.check("and the page view on the old text is closed", !app.ui.global::<Over>().get_page_shown() && app.model.borrow().zoom.is_none());
    t.up(M);
    wait(0.3).await;

    // An edition with a prologue, reset before it's opened: the same chapter, not the same number.
    t.jump(1, 60);
    t.key(J).await;
    t.close();
    wait(0.6).await;
    add(epub(&folder, "safety3", "Selftest Safety", 2, 80, true), true).await;
    let edition = app.model.borrow().books.iter().find(|b| b.id == book.id).cloned();
    let chapters = edition.as_ref().map_or(0, |b| b.chapters.len());
    t.check(format!("the new edition has a prologue: {chapters} chapters"), chapters == 3);
    if let Some(edition) = edition {
        app.model.borrow_mut().reset_chapter(&edition);
        let chapter = app.model.borrow().progress.places.get(&book.id).map(|p| p.position.chapter as i64);
        t.check(format!("Reset Chapter finds the chapter by its text: {chapter:?}"), chapter == Some(2));
    }

    // The library folder changed while one import runs and two wait.
    let other = folder.join("Other Library");
    std::fs::create_dir_all(&other).unwrap();
    let files: Vec<_> = (1..=3).map(|i| epub(&folder, &format!("move{i}"), &format!("Selftest Move {i}"), 150, 200, false)).collect();
    app.importer.borrow_mut().add(files.clone(), false, false);
    app.refresh();
    t.check("an import is under way", until(5.0, || app.importer.borrow().jobs.first().is_some_and(|j| j.book.is_some() && j.unfinished())).await);
    let home = app.library().books_folder().to_path_buf();
    app.use_library_folder(Some(other.clone()));
    settled(&t).await;
    t.check("all three books are in the new folder", until(5.0, || t.books().len() == 3).await);
    let left: Vec<_> = std::fs::read_dir(&home).unwrap().flatten().map(|e| e.file_name().to_string_lossy().into_owned()).collect();
    t.check(format!("and the old one has only what it had: {} thing", left.len()), left == [book.id.clone()]);
    t.check("no row says it failed", !t.jobs().iter().any(|j| j.needs_you()));

    // A read-only folder: read, but no import or delete.
    let mut read_only = std::fs::metadata(&other).unwrap().permissions();
    std::os::unix::fs::PermissionsExt::set_mode(&mut read_only, 0o555);
    std::fs::set_permissions(&other, read_only.clone()).unwrap();
    t.reload();
    wait(0.3).await;
    t.check("a read-only library folder says so", app.model.borrow().access == Access::ReadOnly && app.ui.global::<Shelf>().get_read_only() && !app.ui.global::<Shelf>().get_ready());
    t.command((51, "\u{8}")).await;
    t.check("⌘⌫ does nothing there", !t.asking());
    let id = t.books()[0].clone();
    t.open_id(&id).await;
    t.check("a book still opens", t.open());
    t.close();
    std::os::unix::fs::PermissionsExt::set_mode(&mut read_only, 0o755);
    std::fs::set_permissions(&other, read_only).unwrap();
    t.reload();
    wait(0.6).await;

    // The chosen folder goes missing: said, and not made again.
    std::fs::remove_dir_all(&other).unwrap();
    until(3.0, || app.importer.borrow().jobs.is_empty()).await;
    app.importer.borrow_mut().add([files[0].clone()], false, false);
    app.refresh();
    settled(&t).await;
    let wanted = crate::importer::State::Failed(format!("Can't find the library folder {}.", other.display()));
    let got = t.jobs().first().map(|j| j.state.clone());
    t.check("a missing folder is the reason an import gives", got == Some(wanted));
    if let Some(crate::importer::State::Failed(why)) = &got {
        println!("    it says: {}", why.replace(&*t.home().to_string_lossy(), "HOME"));
    }
    t.reload();
    wait(0.3).await;
    t.check("the library says it can't find it", app.ui.global::<Shelf>().get_gone() && app.ui.global::<Shelf>().get_cells().row_count() == 0);
    app.model.borrow_mut().save(platform::now());
    t.check("and it isn't made again", !other.exists());
    app.use_library_folder(None);
    wait(0.3).await;
    t.check("back to the default folder", t.books() == [book.id.clone()]);

    // A title as long as a novel.
    let long = "word ".repeat(180_000);
    pack(app.library().books_folder(), "long", &long, &[("Chapter 1", plain("w", 1, 20))], 5);
    let began = platform::now();
    t.reload();
    wait(0.05).await;
    let took = platform::now() - began;
    t.check(format!("a 900,000 letter title doesn't freeze the library: {:.2} s", took), took < 1.0 && t.books().len() == 2);
    t.ok()
}

pub async fn damage(app: &Rc<App>) -> bool {
    let t = T::new(app);
    let home = t.home();
    let said = t.problem();
    println!("  it says: {said}");
    let copies = || -> Vec<String> {
        std::fs::read_dir(&home).unwrap().flatten().map(|e| e.file_name().to_string_lossy().into_owned()).filter(|n| n.contains(".damaged")).collect()
    };
    if value("--phase").as_deref() == Some("both") {
        t.check("both warnings show", said.contains("reading places were damaged") && said.contains("settings were damaged"));
        t.check(format!("and a copy of each is kept: {}", copies().len()), copies().len() == 2);
        t.check("a click puts it away", t.press(&said).await && until(1.0, || t.problem().is_empty()).await);
    } else {
        t.check("a file that can't be read is said", said.contains("couldn't be read"));
        shelve(&t, &[("a", 2)], 2, 20);
        t.open_id("a").await;
        t.jump(1, 5);
        t.key(J).await;
        t.close();
        let file = home.join("progress.json");
        let mut open = std::fs::metadata(&file).unwrap().permissions();
        std::os::unix::fs::PermissionsExt::set_mode(&mut open, 0o644);
        std::fs::set_permissions(&file, open).unwrap();
        t.check("and nothing is saved over it", std::fs::read_to_string(&file).is_ok_and(|s| s == r#"{"places":{},"wpm":425}"#));
    }
    t.ok()
}
