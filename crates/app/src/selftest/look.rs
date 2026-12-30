//! Saves pictures of the window to look at. `--out FOLDER` and then either one place in a book (`--at CHAPTER:WORD`,
//! `--playing`), or `--tour`, every screen in turn, in the theme `--theme` names, or
//! `--hard`, the book's biggest status window, longest word and longest short message, found the way the Swift app's test does, or
//! `--shelves`, the library in every state, starting empty, with the EPUBs in `--epubs`.

use std::io::Write;
use std::path::{Path, PathBuf};
use std::rc::Rc;

use asteria_core::{Tag, ThemeName, Token};
use slint::{ComponentHandle, Window};

use super::{has, open_book, press, until, value, wait};
use crate::app::App;
use crate::importer::State;
use crate::platform;
use crate::ui::Shelf;

pub async fn run(app: &Rc<App>) -> bool {
    let Some(out) = value("--out").map(PathBuf::from) else { return false };
    if has("--tour") {
        return tour(app, &out).await;
    }
    if has("--shelves") {
        return shelves(app, &out).await;
    }
    if !open_book(app) {
        return false;
    }
    if has("--hard") {
        return hard(app, &out).await;
    }
    let at = value("--at").unwrap_or("0:0".into());
    let (chapter, word) = at.split_once(':').unwrap_or((&at, "0"));
    go(app, chapter.parse().unwrap_or(0), word.parse().unwrap_or(0));
    wait(0.6).await;
    if has("--playing") {
        press(app, 49, " ");
        wait(1.0).await;
    }
    save(app.ui.window(), &out.join(format!("{}.ppm", value("--name").unwrap_or("look".into()))))
}

async fn hard(app: &Rc<App>, out: &Path) -> bool {
    type Score = fn(&Token) -> usize;
    let picks: [(&str, Score); 3] = [
        ("big-card", |t| if t.tag == Tag::Card { t.text.chars().count() } else { 0 }),
        ("long-word", |t| if t.tag == Tag::Card { 0 } else { t.text.chars().count() }),
        ("system", |t| if t.tag == Tag::System && t.sentence > 3 && t.text.chars().count() < 12 { t.text.chars().count() } else { 0 }),
    ];
    let mut found = [(0, 0, 0); 3];
    {
        let mut model = app.model.borrow_mut();
        let Some(reader) = &mut model.reader else { return false };
        for c in 0..reader.book().chapters.len().min(300) {
            reader.go_to_chapter(c);
            for (t, token) in reader.chapter().tokens.iter().enumerate() {
                for (best, (_, score)) in found.iter_mut().zip(picks) {
                    if score(token) > best.0 {
                        *best = (score(token), c, t);
                    }
                }
            }
        }
    }
    let mut ok = true;
    for ((size, chapter, word), (name, _)) in found.into_iter().zip(picks) {
        if size > 0 {
            go(app, chapter, word as isize);
            wait(0.6).await;
            ok &= save(app.ui.window(), &out.join(format!("{name}.ppm")));
        }
    }
    go(app, 0, 60);
    wait(0.6).await;
    ok && save(app.ui.window(), &out.join("start.ppm"))
}

fn go(app: &Rc<App>, chapter: usize, word: isize) {
    if let Some(reader) = &mut app.model.borrow_mut().reader {
        reader.go_to_chapter(chapter);
        reader.jump(word);
    }
    app.refresh();
}

async fn tour(app: &Rc<App>, out: &Path) -> bool {
    let name = value("--theme").unwrap_or("mocha".into());
    let theme = ThemeName::ALL.into_iter().find(|t| format!("{t:?}").eq_ignore_ascii_case(&name)).unwrap_or_default();
    app.model.borrow_mut().change(|s| s.theme = theme);
    app.refresh();
    let count = std::cell::Cell::new(0);
    let shoot = |window: &Window, what: &str| {
        count.set(count.get() + 1);
        save(window, &out.join(format!("{name}-{:02}-{what}.ppm", count.get())))
    };
    let window = app.ui.window();
    wait(1.0).await;
    let mut ok = shoot(window, "library");
    app.model.borrow_mut().hovered = Some(1);
    app.refresh();
    wait(0.5).await;
    ok &= shoot(window, "hover");
    app.with_picked(|app, book| app.confirm_delete(book));
    wait(0.5).await;
    ok &= shoot(window, "question");
    app.answer(false);

    app.open_from_grid(0);
    wait(0.12).await;
    ok &= shoot(window, "opening");
    wait(0.7).await;
    go(app, 2, 120);
    wait(0.5).await;
    ok &= shoot(window, "paused");
    press(app, 49, " ");
    wait(1.2).await;
    ok &= shoot(window, "playing");
    press(app, 49, " ");
    wait(0.3).await;
    press(app, 17, "t");
    wait(0.5).await;
    ok &= shoot(window, "chapters");
    app.model.borrow_mut().search_chapters("zzzz");
    app.refresh();
    wait(0.3).await;
    ok &= shoot(window, "no-chapters");
    press(app, 53, "\u{1b}");
    wait(0.3).await;
    super::send(app, true, 46, "m");
    wait(1.0).await;
    ok &= shoot(window, "page");
    super::send(app, false, 46, "m");
    wait(0.3).await;

    // The first status window in the book.
    let card = {
        let mut model = app.model.borrow_mut();
        let chapters = model.reader.as_ref().map_or(0, |r| r.book().chapters.len());
        (0..chapters.min(60)).find_map(|c| {
            let reader = model.reader.as_mut()?;
            reader.go_to_chapter(c);
            Some((c, reader.chapter().tokens.iter().position(|t| t.tag == Tag::Card)?))
        })
    };
    if let Some((chapter, word)) = card {
        go(app, chapter, word as isize);
        wait(0.5).await;
        ok &= shoot(window, "card");
    }
    let end = app.model.borrow().reader.as_ref().map_or(0, |r| r.book().chapters.len() - 1);
    go(app, end, 10_000_000);
    if let Some(reader) = &mut app.model.borrow_mut().reader {
        let last = reader.chapter().tokens.len() as isize;
        reader.jump(last - 3);
        reader.play(platform::now());
    }
    app.refresh();
    wait(4.0).await;
    ok &= shoot(window, "end");
    app.model.borrow_mut().close();
    app.refresh();
    wait(0.12).await;
    ok &= shoot(window, "closing");
    wait(0.7).await;

    app.open_settings();
    for (tab, what) in ["reading", "appearance", "library"].into_iter().enumerate() {
        app.settings_tab(tab as i32);
        wait(0.7).await;
        let page = app.settings.borrow().clone();
        ok &= page.is_some_and(|page| shoot(page.ui.window(), &format!("settings-{what}")));
    }
    ok
}

/// The library in every state, in the order the Swift app's `stills` takes them.
async fn shelves(app: &Rc<App>, out: &Path) -> bool {
    let window = app.ui.window();
    let ok = std::cell::Cell::new(true);
    let still = async |name: &str| {
        wait(0.5).await;
        ok.set(ok.get() & save(window, &out.join(format!("{name}.ppm"))));
    };
    let folder = PathBuf::from(value("--epubs").unwrap_or_default());
    let mut files: Vec<PathBuf> = std::fs::read_dir(&folder).into_iter().flatten().flatten().map(|f| f.path()).filter(|f| f.extension().is_some_and(|e| e == "epub")).collect();
    files.sort();
    let settled = || app.importer.borrow().jobs.iter().all(|j| !matches!(j.state, State::Waiting | State::Working(_)));
    let clear = || {
        let ids: Vec<u64> = app.importer.borrow().jobs.iter().map(|j| j.id).collect();
        ids.into_iter().for_each(|id| app.importer.borrow_mut().cancel(id));
        app.refresh();
    };
    app.importer.borrow_mut().done_seconds = 600.0;
    still("empty-library").await;
    app.ui.global::<Shelf>().set_dropping(true);
    still("drop-hover").await;
    app.ui.global::<Shelf>().set_dropping(false);
    let add = |files: Vec<PathBuf>, replace: bool| {
        app.importer.borrow_mut().add(files, replace, false);
        app.refresh();
    };
    add(files.clone(), false);
    wait(0.3).await;
    still("import-working-first").await;
    if !until(120.0, settled).await {
        return false;
    }
    still("import-all-added").await;
    clear();
    let books = app.model.borrow().books.clone();
    for (n, book) in books.into_iter().enumerate().take(3) {
        let mut model = app.model.borrow_mut();
        model.open(book);
        if let Some(reader) = &mut model.reader {
            reader.jump_chapter(3 + n as isize * 40, 0.0);
            reader.jump(50);
        }
        model.close();
        model.effects.clear();
    }
    app.model.borrow_mut().reload();
    app.model.borrow_mut().selected = 1;
    app.refresh();
    still("grid-five-books").await;
    let pdf = std::env::temp_dir().join("asteria-look.pdf");
    let _ = std::fs::write(&pdf, "%PDF-1.4");
    add([vec![pdf.clone()], files[..2].to_vec()].concat(), false);
    until(30.0, settled).await;
    add(files[2..4].to_vec(), true);
    until(10.0, || app.importer.borrow().jobs.iter().any(|j| matches!(j.state, State::Working(p) if p > 0.3))).await;
    still("import-rows-working").await;
    until(60.0, settled).await;
    still("import-rows-added").await;
    clear();
    let _ = std::fs::remove_file(pdf);
    app.with_picked(|app, book| app.confirm_reset(book));
    still("reset-sheet").await;
    app.answer(false);
    let home = app.library().root().to_path_buf();
    app.use_library_folder(Some(home.join("Not plugged in")));
    still("folder-missing").await;
    let shelf = home.join("read-only");
    let _ = std::fs::create_dir_all(&shelf);
    for book in std::fs::read_dir(home.join("books")).into_iter().flatten().flatten().take(3) {
        let _ = std::os::unix::fs::symlink(book.path(), shelf.join(book.file_name()));
    }
    let lock = |mode| { let _ = std::fs::set_permissions(&shelf, std::os::unix::fs::PermissionsExt::from_mode(mode)); };
    lock(0o555);
    app.use_library_folder(Some(shelf.clone()));
    still("folder-read-only").await;
    lock(0o755);
    app.use_library_folder(None);
    ok.get()
}

pub fn save(window: &Window, path: &Path) -> bool {
    let Ok(shot) = window.take_snapshot() else { return false };
    let mut bytes = format!("P6 {} {} 255\n", shot.width(), shot.height()).into_bytes();
    bytes.extend(shot.as_slice().iter().flat_map(|p| [p.r, p.g, p.b]));
    std::fs::File::create(path).and_then(|mut f| f.write_all(&bytes)).is_ok()
}
