//! Joins the model to the window: keys and focus in, words out, and a clock that only runs while there's reading.

use std::cell::{Cell, RefCell};
use std::collections::{BTreeSet, HashMap};
use std::rc::{Rc, Weak};
use std::time::Duration;

use slint::winit_030::winit::event::{ElementState, KeyEvent, WindowEvent};
use slint::winit_030::winit::keyboard::{Key as Typed, KeyCode, ModifiersState, NamedKey, PhysicalKey};
use slint::winit_030::{EventResult, WinitWindowAccessor};
use slint::{ComponentHandle, PlatformError, Timer, TimerMode};

use crate::key::Key;
use crate::model::{Changed, Effect, Model};
use crate::platform::{self, Clock, Frame};
use crate::screen::{Screen, paint};
use crate::ui::{Book, Reading, Theme};

pub struct App {
    pub ui: Book,
    pub model: RefCell<Model>,
    pub screen: RefCell<Screen>,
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
        let app = Rc::new(App {
            ui, model: RefCell::new(model), screen: RefCell::new(screen), clock: RefCell::default(), due: Timer::default(),
            held: RefCell::default(), modifiers: Cell::default(), awake: RefCell::default(), letters: RefCell::default(), on_frame: RefCell::default(), on_key: RefCell::default(),
        });
        app.connect();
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
        self.ui.on_resized(on(self, |app| app.refresh()));
        self.ui.on_problem_closed(on(self, |app| {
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
            WindowEvent::Focused(true) => {
                let mut model = self.model.borrow_mut();
                if model.reader.is_none() {
                    model.reload();
                }
                drop(model);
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
                self.screen.borrow_mut().dress(&self.model.borrow(), &self.ui);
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
        let Some(key) = named(event, self.modifiers.get()) else { return false };
        let used = self.model.borrow_mut().key_down(key, event.repeat, now);
        if used {
            self.held.borrow_mut().insert(event.physical_key, key);
            self.refresh();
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
        self.screen.borrow_mut().dress(&self.model.borrow(), &self.ui);
    }

    /// Shows whatever changed, and starts or stops what follows from it.
    pub fn refresh(self: &Rc<App>) {
        let effects = std::mem::take(&mut self.model.borrow_mut().effects);
        for effect in effects {
            self.carry_out(effect);
        }
        let now = platform::now();
        let model = self.model.borrow();
        self.ui.set_reading(model.reader.is_some());
        self.ui.set_problem(model.problem.as_deref().unwrap_or_default().into());
        self.screen.borrow_mut().show(&model, &self.ui, now);
        self.run_clock(model.playing());
        let stays = model.stays_awake();
        if stays != self.awake.borrow().is_some() {
            *self.awake.borrow_mut() = if stays { platform::stay_awake() } else { None };
        }
        match model.due() {
            Some(due) => {
                let weak = Rc::downgrade(self);
                self.due.start(TimerMode::SingleShot, Duration::from_secs_f64((due - now).max(0.0) + 0.001), move || {
                    if let Some(app) = weak.upgrade() {
                        app.model.borrow_mut().wake(platform::now());
                        app.refresh();
                    }
                });
            }
            None => self.due.stop(),
        }
    }

    fn carry_out(&self, effect: Effect) {
        match effect {
            Effect::HidePointer => platform::hide_pointer(),
            Effect::Dress => self.dress(),
            _ => {}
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
        Typed::Character(letter) => match letter.to_lowercase().as_str() {
            "h" => Some(Key::PreviousChapter),
            "l" => Some(Key::NextChapter),
            "j" => Some(Key::WordBack),
            "k" => Some(Key::WordForward),
            "[" => Some(Key::Rewind),
            "]" => Some(Key::Skip),
            "t" => Some(Key::Chapters),
            "m" => Some(Key::Minimap),
            "b" => Some(Key::Back),
            _ => None,
        },
        _ => None,
    }
}
