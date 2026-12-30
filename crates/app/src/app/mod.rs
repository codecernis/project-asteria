//! Joins the model to the window: keys and focus in, words out, and a clock that only runs while there's reading.

mod library;
mod menus;

use std::cell::{Cell, RefCell};
use std::collections::{BTreeSet, HashMap};
use std::path::PathBuf;
use std::rc::{Rc, Weak};

use asteria_shell::palette::Palette;
use slint::winit_030::winit::event::{ElementState, KeyEvent, WindowEvent};
use slint::winit_030::winit::keyboard::{Key as Typed, KeyCode, ModifiersState, NamedKey, PhysicalKey};
use slint::winit_030::{EventResult, WinitWindowAccessor};
use slint::{ComponentHandle, PlatformError, Timer};

use crate::covers::Covers;
use crate::importer::Importer;
use crate::key::Key;
use crate::model::{Changed, Effect, Model};
use crate::over::Over;
use crate::platform::{self, Choose, Clock, Frame, Opener};
use crate::screen::{Screen, colours, paint};
use crate::settings::SettingsPage;
use crate::shelf::Shelf;
use crate::ui::{Book, Main, Motion, Reading, Theme};
use crate::watcher::Watcher;
use library::{once, wake};

pub struct App {
    pub ui: Book,
    pub model: RefCell<Model>,
    pub screen: RefCell<Screen>,
    pub shelf: RefCell<Shelf>,
    pub over: RefCell<Over>,
    /// Made the first time it's asked for.
    pub settings: RefCell<Option<Rc<SettingsPage>>>,
    pub importer: RefCell<Importer>,
    pub watcher: RefCell<Option<Watcher>>,
    /// The programs in the Open With menu.
    openers: RefCell<Vec<Opener>>,
    asked: library::Asked,
    /// Books on their way to the Trash, and how long to wait for an import that might be theirs.
    leaving: RefCell<Vec<(asteria_core::BookInfo, f64)>>,
    /// Where the last one went, for a self-test to look at.
    pub trashed: RefCell<Option<PathBuf>>,
    /// Self-tests answer the next file chooser with this.
    pub stand_in: Cell<Option<fn(Choose) -> Vec<PathBuf>>>,
    /// The opening or closing cover is up until this goes off.
    landing: Timer,
    /// Goes off when a helper wants a look.
    helpers: Timer,
    clock: RefCell<Option<Clock>>,
    /// Goes off when the model is next due.
    due: Timer,
    /// Keys that went down and haven't come up. An up is matched by its place on the keyboard, whatever its modifiers
    /// or letter, so none can stay "down".
    held: RefCell<HashMap<PhysicalKey, Key>>,
    modifiers: Cell<ModifiersState>,
    awake: RefCell<Option<platform::Awake>>,
    /// Letters the reading font may lack, waiting for a frame with nothing else in it.
    letters: RefCell<BTreeSet<char>>,
    /// Self-tests listen here: each frame, and whether it changed the word.
    pub on_frame: RefCell<Option<Box<dyn FnMut(Frame, Changed)>>>,
    /// And here: each key, and whether the app used it up.
    pub on_key: RefCell<Option<Box<dyn FnMut(bool)>>>,
}

impl App {
    pub fn new(model: Model) -> Result<Rc<App>, PlatformError> {
        let ui = Book::new()?;
        let screen = Screen::new(&model);
        paint(&screen.colours, &ui.global::<Theme>());
        let shelf = Shelf::new(Covers::new(wake()), &screen.others);
        let importer = Importer::new(Importer::beside_app(), model.library.root(), wake());
        let app = Rc::new(App {
            ui, model: RefCell::new(model), screen: RefCell::new(screen), shelf: RefCell::new(shelf), over: RefCell::default(), settings: RefCell::default(), importer: RefCell::new(importer),
            watcher: RefCell::default(), openers: RefCell::default(), asked: Default::default(), leaving: RefCell::default(),
            trashed: RefCell::default(), stand_in: Cell::default(), landing: Timer::default(), helpers: Timer::default(), clock: RefCell::default(), due: Timer::default(),
            held: RefCell::default(), modifiers: Cell::default(), awake: RefCell::default(), letters: RefCell::default(), on_frame: RefCell::default(), on_key: RefCell::default(),
        });
        app.connect();
        app.connect_library();
        app.connect_menus();
        app.dress();
        app.refresh();
        Ok(app)
    }

    fn connect(self: &Rc<App>) {
        let weak = Rc::downgrade(self);
        self.ui.window().on_winit_window_event(move |_, event| match weak.upgrade() {
            Some(app) => app.event(event),
            None => EventResult::Propagate,
        });
        let main = self.ui.global::<Main>();
        main.on_resized(on(self, |app| app.refresh()));
        main.on_problem_closed(on(self, |app| {
            app.model.borrow_mut().problem = None;
            app.refresh();
        }));
        let reading = self.ui.global::<Reading>();
        let weak = Rc::downgrade(self);
        reading.on_map_picked(move |x, y| {
            let Some(app) = weak.upgrade() else { return };
            let picked = app.screen.borrow_mut().map().map(|map| map.pick(f64::from(x), f64::from(y)));
            if let Some(token) = picked {
                app.model.borrow_mut().pick(token);
                app.refresh();
            }
        });
        reading.on_map_released(on(self, |app| {
            if let Some(map) = app.screen.borrow_mut().map() {
                map.release();
            }
            app.model.borrow_mut().save(platform::now());
            app.refresh();
        }));
        let weak = Rc::downgrade(self);
        reading.on_map_resized(move |height| {
            let Some(app) = weak.upgrade() else { return };
            app.screen.borrow_mut().resize_map(f64::from(height));
            app.refresh();
        });
    }

    /// Once the window is there: what the system tells an app rather than its window.
    pub fn hear_the_system(self: &Rc<App>) {
        dress_window(self.ui.window(), &self.screen.borrow().colours);
        let weak = Rc::downgrade(self);
        platform::on_leave(move || weak.upgrade().is_none_or(|app| {
            let goes = app.may_quit();
            if goes {
                app.finish();
            }
            goes
        }));
        platform::on_screen_sleep(on(self, |app| {
            app.model.borrow_mut().screen_slept(platform::now());
            app.refresh();
        }));
        if !crate::selftest::requested() {
            self.ui.window().with_winit_window(platform::remember_place);
        }
    }

    fn event(self: &Rc<App>, event: &WindowEvent) -> EventResult {
        match event {
            WindowEvent::KeyboardInput { event, .. } => {
                let used = self.key(event);
                if let Some(listen) = &mut *self.on_key.borrow_mut() {
                    listen(used);
                }
                if used { EventResult::PreventDefault } else { EventResult::Propagate }
            }
            WindowEvent::ModifiersChanged(now) => {
                self.modifiers.set(now.state());
                // The Mac drops key-ups while ⌘ is down, so ⌘ ends every hold.
                if now.state().super_key() {
                    self.release_all();
                }
                EventResult::Propagate
            }
            WindowEvent::CursorMoved { .. } => {
                self.ui.window().with_winit_window(platform::pointer_moved);
                EventResult::Propagate
            }
            WindowEvent::CloseRequested => {
                self.quit();
                EventResult::PreventDefault
            }
            WindowEvent::Focused(true) => {
                // It's changed in System Settings, so this app comes back to the front afterwards.
                self.ui.global::<Motion>().set_reduced(platform::reduces_motion());
                let mut model = self.model.borrow_mut();
                if model.reader.is_none() {
                    model.reload();
                }
                drop(model);
                if let Some(watcher) = &mut *self.watcher.borrow_mut() {
                    watcher.refresh();
                }
                self.refresh();
                EventResult::Propagate
            }
            WindowEvent::Focused(false) => {
                if !self.model.borrow().ignores_focus {
                    self.held.borrow_mut().clear();
                    self.model.borrow_mut().focus_lost(platform::now());
                    self.refresh();
                }
                EventResult::Propagate
            }
            WindowEvent::ScaleFactorChanged { .. } => {
                // Everything drawn by hand is drawn for the new screen's pixels.
                self.dress();
                let weak = Rc::downgrade(self);
                let _ = slint::spawn_local(async move {
                    if let Some(app) = weak.upgrade() {
                        app.refresh();
                    }
                });
                EventResult::Propagate
            }
            _ => EventResult::Propagate,
        }
    }

    /// Returns whether the key is used up.
    fn key(self: &Rc<App>, event: &KeyEvent) -> bool {
        let now = platform::now();
        if event.state == ElementState::Released {
            let held = self.held.borrow_mut().remove(&event.physical_key);
            if let Some(key) = held {
                self.model.borrow_mut().key_up(key, now);
                self.refresh();
            }
            return false;
        }
        if !event.repeat {
            self.land();
        }
        let named = named(event, self.modifiers.get());
        if self.asking() {
            match named {
                Some(Key::Escape) if !event.repeat => self.answer(false),
                Some(Key::Enter) if !event.repeat => self.answer_main(),
                _ => {}
            }
            // Nothing else means anything while a question is up, but ⌘Q still does.
            return named.is_some();
        }
        let Some(key) = named else { return false };
        // Opening from the grid takes the cover along.
        if matches!(key, Key::Enter | Key::Space) && self.model.borrow().reader.is_none() {
            let model = self.model.borrow();
            let picked = (!model.sheet_is_up && !event.repeat).then_some(model.selected);
            drop(model);
            if let Some(i) = picked {
                self.open_from_grid(i);
            }
            return true;
        }
        let selected = self.model.borrow().selected;
        let used = self.model.borrow_mut().key_down(key, event.repeat, now);
        if used {
            self.held.borrow_mut().insert(event.physical_key, key);
            self.refresh();
            let model = self.model.borrow();
            if model.reader.is_none() && model.selected != selected {
                self.shelf.borrow().reveal(model.selected, &self.ui);
            }
        }
        used
    }

    fn release_all(self: &Rc<App>) {
        let held: Vec<Key> = self.held.borrow_mut().drain().map(|(_, key)| key).collect();
        for key in held {
            self.model.borrow_mut().key_up(key, platform::now());
        }
        self.refresh();
    }

    fn dress(&self) {
        dress_window(self.ui.window(), &colours(self.model.borrow().settings().theme));
        self.screen.borrow_mut().dress(&self.model.borrow(), &self.ui);
        self.shelf.borrow_mut().undress();
        self.over.borrow_mut().undress();
    }

    /// Shows whatever changed, and starts or stops what follows from it.
    pub fn refresh(self: &Rc<App>) {
        let effects = std::mem::take(&mut self.model.borrow_mut().effects);
        let closed = effects.contains(&Effect::Closed);
        for effect in effects {
            self.carry_out(effect);
        }
        let now = platform::now();
        if self.model.borrow().reader.is_none() {
            let colours = self.screen.borrow().colours;
            self.shelf.borrow_mut().show(&mut self.model.borrow_mut(), &self.importer.borrow(), &colours, &self.ui);
        }
        let model = self.model.borrow();
        self.ui.global::<Main>().set_reading(model.reader.is_some());
        self.ui.global::<Main>().set_problem(model.problem.as_deref().unwrap_or_default().into());
        self.screen.borrow_mut().show(&model, &self.ui, now);
        {
            let screen = self.screen.borrow();
            self.over.borrow_mut().show(&model, &screen.page, &screen.colours, &self.ui);
        }
        // The last page has the book's cover.
        if let Some(reader) = model.reader.as_ref().filter(|r| r.at_end() && !r.playing()) {
            let art = self.shelf.borrow_mut().art(reader.book(), &self.screen.borrow().colours);
            let to = self.ui.global::<Reading>();
            to.set_end_has_cover(art.is_some());
            to.set_end_cover(art.unwrap_or_default());
        }
        self.run_clock(model.playing());
        let stays = model.stays_awake();
        if stays != self.awake.borrow().is_some() {
            *self.awake.borrow_mut() = if stays { platform::stay_awake() } else { None };
        }
        match model.due() {
            Some(due) => once(&self.due, due - now, self, |app| {
                app.model.borrow_mut().wake(platform::now());
                app.refresh();
            }),
            None => self.due.stop(),
        }
        drop(model);
        self.show_menus();
        self.show_settings();
        match self.helper_due() {
            Some(due) => once(&self.helpers, due - now, self, |app| app.poll()),
            None => self.helpers.stop(),
        }
        if closed {
            self.closed();
        }
    }

    fn carry_out(self: &Rc<App>, effect: Effect) {
        match effect {
            Effect::HidePointer => {
                self.ui.window().with_winit_window(platform::hide_pointer);
            }
            Effect::Dress => self.dress(),
            Effect::Listed => self.shelf.borrow_mut().load_covers(&self.model.borrow()),
            Effect::Watch => self.start_watching(true),
            // The search field leaves the window with its list, and Slint hands the keys back.
            Effect::LeaveSearch | Effect::Opened | Effect::Closed => {}
        }
    }

    fn run_clock(self: &Rc<App>, on: bool) {
        let mut clock = self.clock.borrow_mut();
        if clock.is_none() && on {
            let weak = Rc::downgrade(self);
            *clock = self.ui.window().with_winit_window(|window| {
                Clock::new(window, move |frame| if let Some(app) = weak.upgrade() { app.frame(frame) })
            }).flatten();
        }
        if let Some(clock) = &*clock {
            clock.run(on);
        }
    }

    /// Something will be on screen at a moment that's coming: what should that be?
    fn frame(self: &Rc<App>, frame: Frame) {
        let changed = self.model.borrow_mut().frame(frame.shown_at, frame.length);
        if let Some(listen) = &mut *self.on_frame.borrow_mut() {
            listen(frame, changed);
        }
        match changed {
            Changed::Word => {
                self.refresh();
                // Now, not at the next frame, which is when Slint's own link may next be asked.
                self.ui.window().with_winit_window(|window| window.request_redraw());
            }
            Changed::Countdown | Changed::Nothing => {
                let model = self.model.borrow();
                let Some(reader) = &model.reader else { return };
                let reading = self.ui.global::<Reading>();
                if changed == Changed::Countdown {
                    self.screen.borrow().show_countdown(reader, &reading, frame.shown_at);
                }
                // The gap between two words that look the same ends between them.
                let shown = !reader.blank(frame.shown_at);
                if shown != reading.get_word_shown() {
                    reading.set_word_shown(shown);
                    self.ui.window().with_winit_window(|window| window.request_redraw());
                } else if !self.screen.borrow_mut().look_ahead(reader) {
                    // Finding a font for a letter takes a while, so one to a frame, before a word needs it.
                    let mut letters = self.letters.borrow_mut();
                    letters.extend(model.new_letters());
                    if let Some(letter) = letters.pop_first() {
                        self.screen.borrow().prepare(letter);
                    }
                }
            }
        }
    }
}

/// The window's own buttons, and the menus and choosers that open from it, dark or light with the page.
pub fn dress_window(window: &slint::Window, colours: &Palette) {
    use slint::winit_030::winit::window::Theme;
    window.with_winit_window(|window| window.set_theme(Some(if colours.dark { Theme::Dark } else { Theme::Light })));
}

/// A callback that does nothing once the app is gone.
fn on(app: &Rc<App>, act: impl Fn(&Rc<App>) + 'static) -> impl Fn() + 'static {
    let weak: Weak<App> = Rc::downgrade(app);
    move || {
        if let Some(app) = weak.upgrade() {
            act(&app);
        }
    }
}

fn named(event: &KeyEvent, held: ModifiersState) -> Option<Key> {
    if held.intersects(ModifiersState::SUPER | ModifiersState::CONTROL | ModifiersState::ALT) {
        return None;
    }
    if event.physical_key == PhysicalKey::Code(KeyCode::Space) {
        return Some(Key::Space);
    }
    match &event.logical_key {
        Typed::Named(NamedKey::ArrowLeft) => Some(Key::Left),
        Typed::Named(NamedKey::ArrowRight) => Some(Key::Right),
        Typed::Named(NamedKey::ArrowUp) => Some(Key::Up),
        Typed::Named(NamedKey::ArrowDown) => Some(Key::Down),
        Typed::Named(NamedKey::Escape) => Some(Key::Escape),
        Typed::Named(NamedKey::Enter) => Some(Key::Enter),
        Typed::Character(typed) => letter(typed).or_else(|| match event.physical_key {
            // On a Russian or Greek keyboard, the key where a Latin one would be.
            PhysicalKey::Code(code) if !typed.is_ascii() => letter(match code {
                KeyCode::KeyH => "h",
                KeyCode::KeyL => "l",
                KeyCode::KeyJ => "j",
                KeyCode::KeyK => "k",
                KeyCode::KeyT => "t",
                KeyCode::KeyM => "m",
                KeyCode::KeyB => "b",
                KeyCode::BracketLeft => "[",
                KeyCode::BracketRight => "]",
                _ => return None,
            }),
            _ => None,
        }),
        _ => None,
    }
}

fn letter(typed: &str) -> Option<Key> {
    Some(match typed.to_lowercase().as_str() {
        "h" => Key::PreviousChapter,
        "l" => Key::NextChapter,
        "j" => Key::WordBack,
        "k" => Key::WordForward,
        "[" => Key::Rewind,
        "]" => Key::Skip,
        "t" => Key::Chapters,
        "m" => Key::Minimap,
        "b" => Key::Back,
        _ => return None,
    })
}
