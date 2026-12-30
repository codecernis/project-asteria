//! The library screen: the grid, deleting, resetting, and where the books live.

use std::path::{Path, PathBuf};

use asteria_core::{BookInfo, Library};

use super::reading::CHAPTER_LOST;
use super::{Effect, Model, Screen};
use crate::key::Key;

impl Model {
    /// Most recently read first, then by title.
    pub fn reload(&mut self) {
        if self.problem.as_deref() == Some(CHAPTER_LOST) {
            self.problem = None;
        }
        self.access = self.library.access();
        let current = self.books.get(self.selected).map(|b| b.id.clone());
        let mut books = self.library.books();
        // Never read is oldest of all; the sort keeps the order by title among equals.
        let read = |b: &BookInfo| self.progress.places.get(&b.id).map_or(f64::NEG_INFINITY, |p| p.updated);
        books.sort_by(|a, b| read(b).total_cmp(&read(a)));
        self.books = books;
        self.selected = self.books.iter().position(|b| Some(&b.id) == current.as_ref()).unwrap_or(0);
        self.effects.push(Effect::Listed);
    }

    pub fn fraction(&self, book: &BookInfo) -> f64 {
        self.progress.places.get(&book.id).map_or(0.0, |p| p.fraction)
    }

    /// The book Delete and ⌘⌫ mean: the open one, else the selected one.
    pub fn target_book(&self) -> Option<&BookInfo> {
        match &self.reader {
            Some(reader) => Some(reader.book()),
            None => self.books.get(self.selected).filter(|_| self.screen == Screen::Library),
        }
    }

    pub fn open_selected(&mut self) {
        if let Some(book) = self.books.get(self.selected).cloned() {
            self.open(book);
        }
    }

    /// Returns false for keys the grid doesn't use. A sheet gets its own keys.
    pub(super) fn library_key(&mut self, key: Key) -> bool {
        if self.sheet_is_up || self.books.is_empty() {
            return false;
        }
        let (last, columns) = (self.books.len() - 1, self.columns.max(1));
        self.hovered = None;
        // From the end of one row to the start of the next is no slide.
        let row = self.selected / columns;
        self.ring_glides = true;
        match key {
            Key::Left | Key::Right => {
                let next = if key == Key::Right { (self.selected + 1).min(last) } else { self.selected.saturating_sub(1) };
                self.ring_glides = next / columns == row;
                self.selected = next;
            }
            Key::Up => self.selected = self.selected.checked_sub(columns).unwrap_or(self.selected),
            // A short last row is still reached from above.
            Key::Down if self.selected + columns <= last => self.selected += columns,
            Key::Down if row < last / columns => self.selected = last,
            Key::Down => {}
            Key::Enter | Key::Space => self.open_selected(),
            _ => return false,
        }
        true
    }

    /// Points the app at a folder and moves nothing; none goes back to the default. An open book is closed first, which
    /// saves its place: it lives in the old folder.
    pub fn use_library_folder(&mut self, folder: Option<&Path>) {
        if self.reader.is_some() {
            self.close();
        }
        self.effects.push(Effect::RestartImports);
        // The default folder is stored as no choice, so it follows the home if that moves.
        let default = self.library.default_folder();
        let folder = folder.filter(|f| !(Library::is_inside(f, &default) && Library::is_inside(&default, f)));
        match self.library.set_books_folder(folder) {
            Ok(()) => self.problem = None,
            Err(error) => self.problem = Some(format!("Couldn't use that folder: {error}")),
        }
        self.selected = 0;
        self.reload();
    }

    /// A pack landed. If that book is open, carry on from where the reader is, not from the last save: the reader's own
    /// position is the newer one.
    pub fn imported(&mut self, id: &str, now: f64) {
        let open = self.reader.as_ref().is_some_and(|r| r.book().id == id);
        // Reading another book: listing the library now could hold up a word, and closing the book does it anyway.
        if self.reader.is_some() && !open {
            return;
        }
        let was_playing = self.playing();
        if open {
            self.save(now);
        }
        self.reload();
        let Some(book) = self.books.iter().find(|b| b.id == id).filter(|_| open).cloned() else { return };
        self.open(book);
        if was_playing && let Some(reader) = &mut self.reader {
            reader.play(now);
            self.settle();
        }
    }

    /// A book is about to go to the Trash. Closes it if it's open, and says which folder to move.
    pub fn leave_book(&mut self, id: &str) -> PathBuf {
        let folder = self.library.pack_folder(id);
        if self.reader.as_ref().is_some_and(|r| r.book().id == id) {
            self.close();
        }
        folder
    }

    /// The start of the chapter the book is at. The speed and the time last read stay.
    pub fn reset_chapter(&mut self, book: &BookInfo) {
        let Some(place) = self.progress.places.get(&book.id) else { return };
        // Found the way opening the book finds it: a replaced EPUB may have gained or lost chapters.
        let load = |i: usize| self.library.chapter(i, book).ok().map(std::rc::Rc::new);
        let chapter = place.position.resolve(book, &load).map(|(chapter, _)| chapter).or_else(|| usize::try_from(place.position.chapter).ok());
        self.move_place(book, chapter.unwrap_or(0));
    }

    /// Back to the first word, so the grid says New.
    pub fn reset_book(&mut self, book: &BookInfo) {
        self.move_place(book, 0);
        if let Some(place) = self.progress.places.get_mut(&book.id) {
            place.fraction = 0.0;
        }
        self.write();
    }

    fn move_place(&mut self, book: &BookInfo, chapter: usize) {
        let (Some(start), Some(place)) = (self.library.start(chapter, book), self.progress.places.get_mut(&book.id)) else { return };
        (place.position, place.fraction) = (start.position, start.fraction);
        self.write();
        self.effects.push(Effect::Listed);
    }

    /// The switch. With no folder yet, returns true: ask for one, and switch on only if it gets one.
    pub fn set_watching(&mut self, on: bool) -> bool {
        self.watch_problem = None;
        if on && self.settings.watch_folder.is_none() {
            return true;
        }
        self.change(|s| s.watching = on);
        false
    }

    /// Not the library folder or inside it: its own new packs would be picked up as books.
    pub fn use_watched_folder(&mut self, folder: &Path, enabling: bool) {
        if Library::is_inside(folder, self.library.books_folder()) {
            self.watch_problem = Some("That's your library folder. Choose another one.".into());
            return;
        }
        self.watch_problem = None;
        let path = folder.to_string_lossy().into_owned();
        // `seen` belongs to the old folder; the new one is adopted when the watcher starts.
        self.change(|s| {
            if s.watch_folder.as_deref() != Some(&path) {
                s.seen = Default::default();
            }
            s.watch_folder = Some(path);
            s.watching |= enabling;
        });
    }
}
