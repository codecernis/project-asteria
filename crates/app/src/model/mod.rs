//! What the screens show, and what keys and clicks do. It knows nothing of Slint: it's handed the time and what
//! happened, and leaves `Effect`s for the app to carry out, so all of it can be tested without a window.

mod library;
mod overlays;
mod reading;

use std::collections::BTreeSet;
use std::rc::Rc;

pub use reading::{CHAPTER_LOST, Changed};

use asteria_core::library::now as today;
use asteria_core::{Access, BookInfo, Library, Pacing, Place, Progress, Reader, Settings};

use crate::chapters::Chapters;
use crate::key::Key;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Screen {
    Library,
    Reader,
}

/// What only the app can do: things of the window's or the system's.
#[derive(Clone, Debug, PartialEq)]
pub enum Effect {
    HidePointer,
    /// Take the keyboard back from the chapter search.
    LeaveSearch,
    /// The colours or the typeface changed.
    Dress,
    ChooseBooks,
    /// A book went from the library to its reader, or back: the cover that opens or closes.
    Opened,
    Closed,
    /// The list of books, or a place in one, changed.
    Listed,
    /// The watched folder or its switch changed.
    Watch,
    /// The library's folder is about to change, so imports begin again in the new one.
    RestartImports,
}

/// The big page view, up while `m` is held.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Zoom {
    /// It was reading when the key went down, and goes on when it's let go.
    resumes: bool,
    /// A word was clicked, so it stays there, paused.
    clicked: bool,
}

/// The chapter list and its search.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct ChapterList {
    pub query: String,
    /// Chapters the query finds, best first, and which row is picked.
    pub matches: Vec<usize>,
    pub selected: usize,
}

pub struct Model {
    pub screen: Screen,
    pub books: Vec<BookInfo>,
    pub progress: Progress,
    pub problem: Option<String>,
    pub selected: usize,
    /// Whether the books folder is there and writable; the library screen says what's wrong.
    pub access: Access,
    pub library: Library,
    settings: Settings,
    pub reader: Option<Reader>,
    pub minimap_visible: bool,
    pub zoom: Option<Zoom>,
    pub chapter_list: Option<ChapterList>,
    /// Cells to a row in the grid, for the arrow keys.
    pub columns: usize,
    /// The picked ring slides to its next cover, unless that's at the other end of another row.
    pub ring_glides: bool,
    /// The cover under the pointer.
    pub hovered: Option<usize>,
    /// A question or a file chooser is up, and has the keys.
    pub sheet_is_up: bool,
    pub watch_missing: bool,
    pub watch_problem: Option<String>,
    pub effects: Vec<Effect>,
    /// Self-tests set this so the system's own focus changes can't spoil a run.
    pub ignores_focus: bool,
    chapters: Option<Rc<Chapters>>,
    saved_at: f64,
    /// `m` went down: when it becomes a hold.
    map_due: Option<f64>,
    /// The speed just changed, and its label is bright until then.
    speed_until: Option<f64>,
    was_playing: bool,
}

impl Model {
    pub fn new(mut library: Library) -> Model {
        let places = library.open_progress();
        let choices = library.open_settings();
        let problems: Vec<String> = [places.problem, choices.problem].into_iter().flatten().collect();
        let mut model = Model {
            screen: Screen::Library, books: Vec::new(), minimap_visible: !places.value.minimap_hidden.unwrap_or(false), progress: places.value,
            problem: None, selected: 0, access: library.access(), library, settings: choices.value, reader: None, zoom: None,
            chapter_list: None, columns: 1, ring_glides: true, hovered: None, sheet_is_up: false, watch_missing: false, watch_problem: None,
            effects: Vec::new(), ignores_focus: false, chapters: None, saved_at: 0.0, map_due: None, speed_until: None, was_playing: false,
        };
        model.reload();
        model.problem = (!problems.is_empty()).then(|| problems.join("\n"));
        model
    }

    pub fn settings(&self) -> &Settings {
        &self.settings
    }

    pub fn open(&mut self, book: BookInfo) {
        let cache = Chapters::new(self.library.clone(), book.clone());
        let place = self.progress.places.get(&book.id);
        let wpm = match place {
            Some(place) => place.wpm.unwrap_or(self.progress.wpm),
            None => self.settings.default_wpm.unwrap_or(self.progress.wpm),
        };
        let (title, load) = (book.title.clone(), cache.clone());
        let Some(mut reader) = Reader::new(book, place.map(|p| &p.position), wpm, move |i| load.load(i)) else {
            self.problem = Some(format!("Couldn't open {title}. Import it again."));
            return;
        };
        self.problem = None;
        tune(&self.settings, &mut reader);
        // The open book may have just been replaced: the zoom and chapter list would still be the old one's.
        self.end_overlays();
        self.chapters = Some(cache);
        self.reader = Some(reader);
        self.was_playing = false;
        self.screen = Screen::Reader;
        self.effects.push(Effect::Opened);
    }

    pub fn close(&mut self) {
        self.end_overlays();
        self.save_now();
        self.reader = None;
        self.chapters = None;
        self.screen = Screen::Library;
        self.reload();
        self.selected = 0; // the book just closed, now the most recent
        self.effects.push(Effect::Closed);
    }

    /// Keeps the place in the open book.
    pub fn save(&mut self, now: f64) {
        self.saved_at = now;
        self.save_now();
    }

    fn save_now(&mut self) {
        let Some(reader) = &self.reader else { return };
        self.progress.places.insert(reader.book().id.clone(), Place {
            fraction: reader.book_fraction(), position: reader.position(), updated: today(), wpm: Some(reader.wpm()),
        });
        self.write();
    }

    pub fn write(&mut self) {
        if let Err(error) = self.library.save_progress(&self.progress) {
            self.problem = Some(format!("Couldn't save your place: {error}"));
        }
    }

    /// Edit the settings, save them and put them to use.
    pub fn change(&mut self, edit: impl FnOnce(&mut Settings)) {
        let before = self.settings.clone();
        edit(&mut self.settings);
        if self.settings == before {
            return;
        }
        if let Err(error) = self.library.save_settings(&self.settings) {
            self.problem = Some(format!("Couldn't save your settings: {error}"));
        }
        if self.settings.theme != before.theme || self.settings.font != before.font {
            self.effects.push(Effect::Dress);
        }
        if let Some(reader) = &mut self.reader {
            tune(&self.settings, reader);
        }
        // `seen` changes all the time; only a new folder or the switch starts the watcher afresh.
        if self.settings.watching != before.watching || self.settings.watch_folder != before.watch_folder {
            self.effects.push(Effect::Watch);
        }
    }

    /// Returns false for keys this screen doesn't use.
    pub fn key_down(&mut self, key: Key, repeat: bool, now: f64) -> bool {
        let Some(reader) = &mut self.reader else { return self.library_key(key) };
        reader.touched(now);
        let used = self.reader_key(key, repeat, now);
        self.settle();
        used
    }

    /// When something is next due: the end of a tap, or of a bright label. The app calls `wake` then.
    pub fn due(&self) -> Option<f64> {
        [self.map_due, self.speed_until].into_iter().flatten().reduce(f64::min)
    }

    pub fn wake(&mut self, now: f64) {
        if self.map_due.is_some_and(|due| now >= due) {
            self.map_due = None;
            self.open_zoom();
        }
        if self.speed_until.is_some_and(|due| now >= due) {
            self.speed_until = None;
        }
        self.settle();
    }

    pub fn speed_changed(&self) -> bool {
        self.speed_until.is_some()
    }

    /// Letters just met that the reading font may lack.
    pub fn new_letters(&self) -> BTreeSet<char> {
        self.chapters.as_ref().map(|c| c.letters()).unwrap_or_default()
    }

    pub fn playing(&self) -> bool {
        self.reader.as_ref().is_some_and(Reader::playing)
    }

    /// Reading needs no key presses, so the computer would think nobody's there. But a window that waits for Space could
    /// wait all night.
    pub fn stays_awake(&self) -> bool {
        self.reader.as_ref().is_some_and(|r| r.playing() && !r.waiting())
    }

    /// The pointer goes when reading starts.
    fn settle(&mut self) {
        let playing = self.playing();
        if playing && !self.was_playing {
            self.effects.push(Effect::HidePointer);
        }
        self.was_playing = playing;
    }
}

/// The reading choices, for the book that's open.
fn tune(settings: &Settings, reader: &mut Reader) {
    reader.ramp_enabled = settings.ramp_up;
    reader.set_pacing(Pacing { pauses: settings.pauses, cards: settings.cards });
    reader.stops_at_chapter_end = settings.stops_at_chapter_end;
    reader.idle_seconds = (settings.idle_minutes > 0).then_some(settings.idle_minutes as f64 * 60.0);
}
