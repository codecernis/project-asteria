//! The library's side of the app: imports, the watched folder, covers, menus, questions and the cover that opens.

use std::cell::Cell;
use std::path::PathBuf;
use std::rc::Rc;
use std::sync::Arc;
use std::time::Duration;

use asteria_core::{BookInfo, Library, quit_check};
use slint::winit_030::WinitWindowAccessor;
use slint::{ComponentHandle, ModelRc, SharedString, Timer, TimerMode, VecModel, Weak as UiWeak};

use super::{App, on};
use crate::importer::Wake;
use crate::platform::{self, Choose};
use crate::ui::{Book, Files, Flight, Question, Shelf as To};
use crate::watcher::Watcher;

/// What a yes to the question does.
type Then = Box<dyn FnOnce(&Rc<App>)>;

#[derive(Default)]
pub struct Asked(Cell<Option<Then>>);

thread_local! {
    /// The one app, for what's heard on other threads to come back to.
    static HERE: std::cell::RefCell<std::rc::Weak<App>> = const { std::cell::RefCell::new(std::rc::Weak::new()) };
}

/// Has the app look at what its helpers heard, from any thread.
pub fn wake() -> Wake {
    Arc::new(|| {
        let _ = slint::invoke_from_event_loop(|| {
            if let Some(app) = HERE.with_borrow(|app| app.upgrade()) {
                app.poll();
            }
        });
    })
}

impl App {
    pub(super) fn connect_library(self: &Rc<App>) {
        HERE.set(Rc::downgrade(self));
        let to = self.ui.global::<To>();
        to.set_reveal(platform::REVEAL.into());
        to.on_import(on(self, |app| app.choose_books()));
        to.on_choose_folder(on(self, |app| app.choose_library_folder()));
        to.on_replace_all(on(self, |app| app.with_importer(|i| i.replace_all())));
        to.on_replace(self.with_id(|app, id| app.with_importer(|i| i.replace(id))));
        to.on_cancel(self.with_id(|app, id| app.with_importer(|i| i.cancel(id))));
        to.on_dismiss(self.with_id(|app, id| app.with_importer(|i| i.dismiss(id))));
        to.on_left(on(self, |app| app.hover(None)));
        let weak = Rc::downgrade(self);
        to.on_hovered(move |x, y| if let Some(app) = weak.upgrade() { app.hover(app.cell_at(x, y)) });
        let weak = Rc::downgrade(self);
        to.on_clicked(move |x, y| if let Some(app) = weak.upgrade() && let Some(i) = app.cell_at(x, y) { app.open_from_grid(i) });
        to.on_open_cell(self.with_id(|app, i| app.open_from_grid(i as usize)));
        let weak = Rc::downgrade(self);
        to.on_menu_for(move |x, y| weak.upgrade().is_some_and(|app| app.cell_at(x, y).is_some_and(|i| app.fill_menu(i))));
        to.on_open_in(self.with_id(|app, i| {
            if let (Some(file), Some(opener)) = (app.original(), app.openers.borrow().get(i as usize)) {
                platform::open_with(&file, opener);
            }
        }));
        to.on_revealed(on(self, |app| if let Some(file) = app.original() { platform::reveal(&file) }));
        to.on_chapter_reset(on(self, |app| app.with_picked(|app, book| {
            app.model.borrow_mut().reset_chapter(book);
            app.refresh();
        })));
        to.on_book_reset(on(self, |app| app.with_picked(|app, book| app.confirm_reset(book))));
        to.on_reimported(on(self, |app| app.with_picked(|app, book| app.reimport(book))));
        to.on_deleted(on(self, |app| app.with_picked(|app, book| app.confirm_delete(book))));

        let question = self.ui.global::<Question>();
        let weak = Rc::downgrade(self);
        question.on_answered(move |yes| if let Some(app) = weak.upgrade() { app.answer(yes) });

        let files = self.ui.global::<Files>();
        let weak = Rc::downgrade(self);
        files.on_wanted(move |data| {
            data.has_file_paths() && weak.upgrade().is_some_and(|app| {
                let model = app.model.borrow();
                model.reader.is_none() && !model.sheet_is_up
            })
        });
        let weak = Rc::downgrade(self);
        files.on_dropped(move |data| {
            let (Some(app), Ok(paths)) = (weak.upgrade(), data.file_paths()) else { return };
            let files: Vec<PathBuf> = paths.into_iter().map(Into::into).collect();
            app.with_importer(|i| i.add(files, false, false));
        });
    }

    fn with_id(self: &Rc<App>, act: impl Fn(&Rc<App>, u64) + 'static) -> impl Fn(i32) + 'static {
        let weak = Rc::downgrade(self);
        move |id| if let Some(app) = weak.upgrade() { act(&app, id as u64) }
    }

    /// The picked book, which a right-click picks.
    pub fn with_picked(self: &Rc<App>, act: impl FnOnce(&Rc<App>, &BookInfo)) {
        let book = self.model.borrow().target_book().cloned();
        if let Some(book) = book {
            act(self, &book);
        }
    }

    fn with_importer(self: &Rc<App>, act: impl FnOnce(&mut crate::importer::Importer)) {
        act(&mut self.importer.borrow_mut());
        self.save_seen();
        self.refresh();
    }

    /// Called once, at launch. Tidying can bring back a book whose import died halfway through the swap.
    pub fn start_library(self: &Rc<App>) {
        self.start_watching(false);
        self.importer.borrow().tidy();
    }

    /// Looks at what the importer, the watcher and the cover store have heard.
    pub fn poll(self: &Rc<App>) {
        let now = platform::now();
        let news = self.importer.borrow_mut().poll(now);
        for id in news.landed {
            self.model.borrow_mut().imported(&id, now);
        }
        if news.tidied && self.model.borrow().reader.is_none() {
            self.model.borrow_mut().reload();
        }
        let looked = self.watcher.borrow_mut().as_mut().map(|w| {
            let model = self.model.borrow();
            w.poll(now, || model.library.access() == asteria_core::Access::Ready)
        });
        if let Some(looked) = looked {
            if let Some(there) = looked.there {
                self.model.borrow_mut().watch_missing = !there;
            }
            if !looked.new.is_empty() {
                self.importer.borrow_mut().add(looked.new, false, true);
            }
        }
        self.save_seen();
        self.shelf.borrow_mut().covers.poll();
        self.try_delete();
        self.refresh();
    }

    // The watched folder

    /// Replaces any watcher with one for the saved folder, or none if it's off. `adopt` is for a folder just switched on
    /// or chosen: what's in it already isn't new. At launch it isn't, so files that came while the app was closed are.
    pub(super) fn start_watching(self: &Rc<App>, adopt: bool) {
        *self.watcher.borrow_mut() = None;
        let mut model = self.model.borrow_mut();
        model.watch_missing = false;
        let settings = model.settings();
        if let (true, Some(folder)) = (settings.watching, &settings.watch_folder) {
            *self.watcher.borrow_mut() = Some(Watcher::new(folder.as_ref(), settings.seen.clone(), adopt, wake()));
        }
    }

    /// Saves what the watcher has seen, less the files still being imported or asked about: quitting now has to find those
    /// again at the next launch.
    fn save_seen(&self) {
        let watcher = self.watcher.borrow();
        let Some(watcher) = &*watcher else { return };
        let mut seen = watcher.seen().clone();
        for job in self.importer.borrow().jobs.iter().filter(|j| j.unfinished() && j.file.parent() == Some(&watcher.folder)) {
            seen.remove(job.file.file_name().unwrap_or_default().to_string_lossy().as_ref());
        }
        self.model.borrow_mut().change(|s| s.seen = seen);
    }

    // Files and folders

    /// ⌘O and the Import button.
    pub fn choose_books(self: &Rc<App>) {
        let model = self.model.borrow();
        if model.reader.is_some() || model.access != asteria_core::Access::Ready {
            return;
        }
        drop(model);
        self.choose(Choose::Books, |app, files| app.with_importer(|i| i.add(files, false, false)));
    }

    /// `enabling`: the switch was thrown with no folder chosen yet, so choosing one switches it on.
    pub fn choose_watched_folder(self: &Rc<App>, enabling: bool) {
        self.choose(Choose::WatchedFolder, move |app, folders| if let Some(folder) = folders.first() {
            app.model.borrow_mut().use_watched_folder(folder, enabling);
        });
    }

    pub fn choose_library_folder(self: &Rc<App>) {
        self.choose(Choose::LibraryFolder, |app, folders| if let Some(folder) = folders.first() { app.use_library_folder(Some(folder.clone())) });
    }

    pub fn choose(self: &Rc<App>, what: Choose, then: impl FnOnce(&Rc<App>, Vec<PathBuf>) + 'static) {
        if self.model.borrow().sheet_is_up {
            return;
        }
        self.model.borrow_mut().sheet_is_up = true;
        let weak = Rc::downgrade(self);
        let done = move |picked: Vec<PathBuf>| {
            let Some(app) = weak.upgrade() else { return };
            app.model.borrow_mut().sheet_is_up = false;
            if !picked.is_empty() {
                then(&app, picked);
            }
            app.refresh();
        };
        if let Some(answer) = self.stand_in.take() {
            // A self-test answers in place of a person.
            return done(answer(what));
        }
        // On the window that asked.
        let settings = self.settings.borrow();
        let on = settings.as_ref().filter(|page| page.focused()).map_or_else(|| self.ui.window(), |page| page.ui.window());
        on.with_winit_window(|window| platform::choose(window, what, done));
    }

    /// Imports under way start again, so their books land in the new folder.
    pub fn use_library_folder(self: &Rc<App>, folder: Option<PathBuf>) {
        self.importer.borrow_mut().hold();
        self.model.borrow_mut().use_library_folder(folder.as_deref());
        self.importer.borrow_mut().go();
        self.refresh();
    }

    // The menu

    /// The picked book's EPUB, if it's still where it was.
    fn original(&self) -> Option<PathBuf> {
        self.model.borrow().target_book()?.source.as_ref().map(PathBuf::from).filter(|f| f.exists())
    }

    fn fill_menu(self: &Rc<App>, i: usize) -> bool {
        {
            let mut model = self.model.borrow_mut();
            if model.sheet_is_up {
                return false;
            }
            model.ring_glides = true;
            model.selected = i;
        }
        self.refresh();
        let (file, model, to) = (self.original(), self.model.borrow(), self.ui.global::<To>());
        let Some(book) = model.books.get(i) else { return false };
        let openers = file.as_deref().map(platform::openers).unwrap_or_default();
        let names: Vec<SharedString> = openers.iter().map(|o| if o.usual { format!("{} (default)", o.name) } else { o.name.clone() }.into()).collect();
        to.set_openers(ModelRc::new(VecModel::from(names)));
        *self.openers.borrow_mut() = openers;
        // A greyed item says why in its own words: there's nowhere else to.
        let why = |ok: bool, name: &str, why: &str| SharedString::from(if ok { name.into() } else { format!("{name} ({why})") });
        to.set_has_original(file.is_some());
        let lost = if book.source.is_none() { "import this book again to link its EPUB" } else { "the original EPUB has moved" };
        to.set_open_with(why(file.is_some(), "Open With", lost));
        let started = model.fraction(book) > 0.0;
        to.set_started(started);
        to.set_reset_chapter(why(started, "Reset Chapter Progress", "not started"));
        to.set_reset_book(why(started, "Reset Book Progress…", "not started"));
        let writable = model.access == asteria_core::Access::Ready;
        to.set_writable(writable);
        // Without the original, it asks for the file.
        to.set_reimport(why(writable, if file.is_some() { "Re-import" } else { "Re-import…" }, "the library folder is read-only"));
        to.set_delete(why(writable, "Delete…", "the library folder is read-only"));
        true
    }

    // Questions

    pub fn ask(self: &Rc<App>, asks: &str, detail: &str, yes: &str, then: impl FnOnce(&Rc<App>) + 'static) {
        if self.model.borrow().sheet_is_up {
            return;
        }
        let to = self.ui.global::<Question>();
        to.set_asks(asks.into());
        to.set_detail(detail.into());
        to.set_yes(yes.into());
        to.set_no("Cancel".into());
        to.set_no_first(false);
        to.set_shown(true);
        self.asked.0.set(Some(Box::new(then)));
        self.model.borrow_mut().sheet_is_up = true;
        self.hover(None);
    }

    pub fn asking(&self) -> bool {
        self.ui.global::<Question>().get_shown()
    }

    /// Return: the button that stands out.
    pub(super) fn answer_main(self: &Rc<App>) {
        self.answer(!self.ui.global::<Question>().get_no_first());
    }

    pub fn answer(self: &Rc<App>, yes: bool) {
        self.ui.global::<Question>().set_shown(false);
        self.model.borrow_mut().sheet_is_up = false;
        let then = self.asked.0.take();
        if let (true, Some(then)) = (yes, then) {
            then(self);
        }
        self.refresh();
    }

    pub fn confirm_reset(self: &Rc<App>, book: &BookInfo) {
        let of = book.clone();
        self.ask(&format!("Go back to the start of “{}”?", crate::shelf::start(&book.title)), "", "Reset", move |app| app.model.borrow_mut().reset_book(&of));
    }

    pub fn confirm_delete(self: &Rc<App>, book: &BookInfo) {
        let of = book.clone();
        let asks = format!("Move “{}” to the Trash?", crate::shelf::start(&book.title));
        self.ask(&asks, "Your EPUB file and your reading place are kept.", "Move to Trash", move |app| app.delete(of));
    }

    /// Books added by hand that aren't in yet would be lost. Returns whether to go now; if not, it asks.
    pub fn quit(self: &Rc<App>) {
        if self.may_quit() {
            let _ = slint::quit_event_loop();
        }
    }

    pub(super) fn may_quit(self: &Rc<App>) -> bool {
        let Some(message) = quit_check::warning(self.importer.borrow().unfinished_by_hand()) else { return true };
        if crate::selftest::requested() && !crate::selftest::has("--asks") {
            return true;
        }
        if self.model.borrow().sheet_is_up {
            return false;
        }
        self.ask("Quit Asteria?", &message, "Quit", |_| {
            let _ = slint::quit_event_loop();
        });
        let to = self.ui.global::<Question>();
        to.set_no("Keep Importing".into());
        to.set_no_first(true);
        false
    }

    // Importing again, and deleting

    /// From the original; with no original in reach, ask for the file.
    pub fn reimport(self: &Rc<App>, book: &BookInfo) {
        match book.source.as_ref().map(PathBuf::from).filter(|f| f.exists()) {
            Some(file) => self.with_importer(|i| i.add([file], true, false)),
            None => self.choose_books(),
        }
    }

    /// Stops that book's imports, closes it if open, then moves its pack to the Trash.
    pub fn delete(self: &Rc<App>, book: BookInfo) {
        self.leaving.borrow_mut().push((book, platform::now() + 10.0));
        self.try_delete();
    }

    fn try_delete(self: &Rc<App>) {
        // A running import that hasn't named its book yet might be this one, so wait for the name, but not for ever.
        let now = platform::now();
        let named = !self.importer.borrow().unnamed();
        let ready: Vec<BookInfo> = self.leaving.borrow_mut().extract_if(.., |(_, end)| named || now > *end).map(|(book, _)| book).collect();
        for book in ready {
            self.importer.borrow_mut().stop_book(&book.id, book.source.as_deref().map(AsRef::as_ref));
            let folder = self.model.borrow_mut().leave_book(&book.id);
            std::thread::spawn(move || {
                let went = platform::trash(&folder);
                let _ = slint::invoke_from_event_loop(move || {
                    let Some(app) = HERE.with_borrow(|app| app.upgrade()) else { return };
                    match went {
                        Ok(to) => *app.trashed.borrow_mut() = Some(to),
                        Err(_) => app.model.borrow_mut().problem = Some(format!("Couldn't move {} to the Trash.", crate::shelf::start(&book.title))),
                    }
                    app.model.borrow_mut().reload();
                    app.refresh();
                });
            });
        }
    }

    // The grid, and the cover that opens

    fn cell_at(&self, x: f32, y: f32) -> Option<usize> {
        self.shelf.borrow().index(f64::from(x), f64::from(y), self.model.borrow().books.len())
    }

    fn hover(self: &Rc<App>, i: Option<usize>) {
        let i = i.filter(|_| !self.model.borrow().sheet_is_up);
        if self.model.borrow().hovered != i {
            self.model.borrow_mut().hovered = i;
            self.refresh();
        }
    }

    pub fn open_from_grid(self: &Rc<App>, i: usize) {
        let Some(book) = self.model.borrow().books.get(i).cloned() else { return };
        if self.model.borrow().sheet_is_up {
            return;
        }
        let from = self.shelf.borrow().cover_in_window(i, &self.ui);
        let colours = self.screen.borrow().colours;
        let art = self.shelf.borrow_mut().art(&book, &colours);
        self.model.borrow_mut().hovered = None;
        self.model.borrow_mut().open(book);
        let opened = self.model.borrow().reader.is_some();
        self.refresh();
        if opened {
            self.fly(true, art.zip(from), self.middle());
        }
    }

    /// The book closes into its cover, which is first now, as the one read last.
    pub(super) fn closed(self: &Rc<App>) {
        let first = self.model.borrow().books.first().cloned();
        let colours = self.screen.borrow().colours;
        let art = first.and_then(|book| self.shelf.borrow_mut().art(&book, &colours));
        self.ui.global::<To>().set_scroll(0.0);
        let to = self.shelf.borrow().cover_in_window(0, &self.ui);
        let middle = self.middle();
        self.fly(false, art.filter(|_| to.is_some()).map(|a| (a, middle)), to.unwrap_or(middle));
    }

    /// A cover as big as the page allows, in the middle of the window.
    fn middle(&self) -> [f32; 4] {
        let size = self.ui.window().size().to_logical(self.ui.window().scale_factor());
        let (width, height) = (285.0, 427.5);
        [(size.width - width) / 2.0, (size.height - height) / 2.0, width, height]
    }

    fn fly(self: &Rc<App>, leaving: bool, from: Option<(slint::Image, [f32; 4])>, end: [f32; 4]) {
        let to = self.ui.global::<Flight>();
        to.set_flying(false);
        to.set_leaving(leaving);
        to.set_has_cover(from.is_some());
        let (cover, start) = from.unwrap_or((slint::Image::default(), end));
        to.set_cover(cover);
        to.set_from_x(start[0]);
        to.set_from_y(start[1]);
        to.set_from_width(start[2]);
        to.set_to_x(end[0]);
        to.set_to_y(end[1]);
        to.set_to_width(end[2]);
        to.set_flying(true);
        let ui: UiWeak<Book> = self.ui.as_weak();
        self.landing.start(TimerMode::SingleShot, Duration::from_millis(450), move || {
            if let Some(ui) = ui.upgrade() {
                ui.global::<Flight>().set_flying(false);
            }
        });
    }

    /// Nothing covers the word once there's a key to answer.
    pub(super) fn land(&self) {
        if self.landing.running() {
            self.landing.stop();
            self.ui.global::<Flight>().set_flying(false);
        }
    }

    /// ⌘⌫.
    pub fn delete_target(self: &Rc<App>) {
        let model = self.model.borrow();
        if model.chapter_list.is_some() || model.library.access() != asteria_core::Access::Ready {
            return;
        }
        drop(model);
        self.with_picked(|app, book| app.confirm_delete(book));
    }

    pub(super) fn can_delete(&self) -> bool {
        let model = self.model.borrow();
        model.target_book().is_some() && !model.sheet_is_up && model.chapter_list.is_none() && model.access == asteria_core::Access::Ready
    }

    pub(super) fn can_import(&self) -> bool {
        let model = self.model.borrow();
        model.reader.is_none() && !model.sheet_is_up && model.access == asteria_core::Access::Ready
    }

    /// When a helper next wants a look without being woken.
    pub(super) fn helper_due(&self) -> Option<f64> {
        let watcher = self.watcher.borrow().as_ref().and_then(Watcher::due);
        // A book waiting to be deleted is looked at again shortly.
        let leaving = self.leaving.borrow().first().map(|(_, end)| *end);
        [self.importer.borrow().due(), watcher, leaving].into_iter().flatten().reduce(f64::min)
    }

    /// Nothing may outlive the app, and whatever was still on its way from the watched folder is found again next time.
    pub fn finish(self: &Rc<App>) {
        self.model.borrow_mut().save(platform::now());
        self.importer.borrow_mut().stop_all();
        self.save_seen();
    }

    pub fn library(&self) -> Library {
        self.model.borrow().library.clone()
    }
}

/// So a timer can be told to start afresh.
pub(super) fn once(timer: &Timer, seconds: f64, app: &Rc<App>, act: impl Fn(&Rc<App>) + 'static) {
    timer.start(TimerMode::SingleShot, Duration::from_secs_f64(seconds.max(0.0) + 0.001), on(app, act));
}
