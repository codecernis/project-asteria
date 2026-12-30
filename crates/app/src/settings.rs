//! The Settings window: what it shows, and the sample at the top, a real reader over a few made-up lines, so a choice can
//! be seen and not guessed at.

use std::cell::{Cell, RefCell};
use std::path::Path;
use std::rc::{Rc, Weak};

use asteria_core::settings::{LARGEST_TEXT, SMALLEST_TEXT, TEXT_STEP};
use asteria_core::{Cards, Pacing, Pauses, Reader, ReadingFont, ThemeName, sample};
use asteria_shell::faces::{self, Weight};
use asteria_shell::word::{Typeface, Word};
use slint::winit_030::winit::event::WindowEvent;
use slint::winit_030::{EventResult, WinitWindowAccessor};
use slint::{ComponentHandle, Model as _, ModelRc, PlatformError, VecModel};

use crate::app::App;
use crate::platform::{self, Clock, Frame};
use crate::screen::{self, Stage, colour, colours, family, image, paint};
use crate::ui::{Choices, Menus, Drawn, Motion, SettingsWindow, Swatch, Theme};

const PAUSES: [Pauses; 3] = [Pauses::Short, Pauses::Normal, Pauses::Long];
const CARDS: [Cards; 4] = [Cards::Shorter, Cards::Normal, Cards::Longer, Cards::Wait];
const IDLE: [i64; 4] = [0, 10, 20, 30];
/// The sample's size: its box inside the window, and its letters.
const BOX: (f32, f32) = (472.0, 112.0);
const LETTERS: f32 = 30.0;

pub struct SettingsPage {
    pub ui: SettingsWindow,
    face: RefCell<Option<(ReadingFont, Typeface)>>,
    reader: RefCell<Option<Reader>>,
    choice: Cell<Option<(Pacing, i64, bool, bool)>>,
    clock: RefCell<Option<Clock>>,
    focused: Cell<bool>,
    /// The font the four themes are drawn in now, and how fine.
    swatches: Cell<Option<(ReadingFont, u32)>>,
}

impl SettingsPage {
    pub fn new(app: &Rc<App>) -> Result<Rc<SettingsPage>, PlatformError> {
        let page = Rc::new(SettingsPage {
            ui: SettingsWindow::new()?, face: RefCell::default(), reader: RefCell::default(), choice: Cell::default(), clock: RefCell::default(),
            focused: Cell::new(false), swatches: Cell::default(),
        });
        let to = page.ui.global::<Choices>();
        to.set_reveal(platform::REVEAL.into());
        to.set_version(concat!("Asteria ", env!("CARGO_PKG_VERSION")).into());
        connect(app, &to);
        let weak = Rc::downgrade(app);
        page.ui.global::<Menus>().on_chosen(move |what| if let Some(app) = weak.upgrade() { app.choose_menu(&what) });
        let (weak, back) = (Rc::downgrade(app), Rc::downgrade(&page));
        page.ui.window().on_winit_window_event(move |_, event| {
            if let (Some(page), Some(app)) = (back.upgrade(), weak.upgrade()) {
                match event {
                    WindowEvent::Focused(on) => {
                        page.focused.set(*on);
                        page.show(&app);
                    }
                    // The words are pictures, drawn for one screen. Slint hears of the new one after this.
                    WindowEvent::ScaleFactorChanged { .. } => {
                        let _ = slint::spawn_local(async move { page.show(&app) });
                    }
                    _ => {}
                }
            }
            EventResult::Propagate
        });
        let back = Rc::downgrade(&page);
        page.ui.window().on_close_requested(move || {
            if let Some(page) = back.upgrade() {
                page.focused.set(false);
                page.run();
            }
            slint::CloseRequestResponse::HideWindow
        });
        page.show(app);
        Ok(page)
    }

    pub fn focused(&self) -> bool {
        self.focused.get()
    }

    pub fn close(&self) {
        self.focused.set(false);
        self.run();
        let _ = self.ui.hide();
    }

    /// Everything on the page, from the settings as they are.
    pub fn show(self: &Rc<Self>, app: &Rc<App>) {
        let model = app.model.borrow();
        let settings = model.settings();
        let to = self.ui.global::<Choices>();
        paint(&colours(settings.theme), &self.ui.global::<Theme>());
        crate::app::dress_window(self.ui.window(), &colours(settings.theme));
        self.ui.global::<Motion>().set_reduced(platform::reduces_motion());
        let wpm = default_wpm(app.model.borrow().settings().default_wpm, model.progress.wpm);
        to.set_wpm(wpm as i32);
        to.set_ramp(settings.ramp_up);
        to.set_pauses(index(&PAUSES, &settings.pauses));
        to.set_cards(index(&CARDS, &settings.cards));
        to.set_stops(settings.stops_at_chapter_end);
        to.set_idle(index(&IDLE, &settings.idle_minutes));
        to.set_theme(index(&ThemeName::ALL, &settings.theme));
        to.set_face(index(&ReadingFont::ALL, &settings.font));
        to.set_text_size(format!("{:.0}%", settings.text_scale * 100.0).into());
        to.set_can_shrink(settings.text_scale > SMALLEST_TEXT + 0.01);
        to.set_can_grow(settings.text_scale < LARGEST_TEXT - 0.01);
        to.set_guides(settings.guides);
        to.set_map(model.minimap_visible);
        to.set_hints(settings.key_hints);
        to.set_word_only(settings.word_only);
        let screen = app.screen.borrow();
        let wide = |text: &str| screen.plain_width(text, 12.0);
        let folder = model.library.books_folder();
        to.set_folder(shorten(&tilde(folder), 418.0, &wide).into());
        to.set_folder_custom(folder != model.library.default_folder());
        to.set_watching(settings.watching);
        to.set_watched(settings.watch_folder.as_deref().map(|f| shorten(&tilde(Path::new(f)), 337.0, &wide)).unwrap_or_default().into());
        let lost = (model.watch_missing && settings.watching).then(|| "This folder can't be found.".to_owned());
        to.set_watch_problem([lost, model.watch_problem.clone()].into_iter().flatten().collect::<Vec<_>>().join("\n").into());

        if self.face.borrow().as_ref().is_none_or(|(font, _)| *font != settings.font) {
            *self.face.borrow_mut() = Some((settings.font, faces::open(family(settings.font), Weight::Medium, &app.screen.borrow().others)));
        }
        let drawn = Some((settings.font, self.ui.window().scale_factor().to_bits()));
        if self.swatches.replace(drawn) != drawn || to.get_themes().row_count() == 0 {
            to.set_themes(ModelRc::new(VecModel::from(self.draw_themes())));
        }
        let plays = to.get_tab() == 0 && !platform::reduces_motion();
        let choice = (Pacing { pauses: settings.pauses, ..Pacing::default() }, wpm, settings.ramp_up, plays);
        if self.choice.replace(Some(choice)) != Some(choice) {
            *self.reader.borrow_mut() = self.begin();
        }
        let stage = self.stage(settings.text_scale as f32);
        to.set_anchor_x(stage.anchor_x());
        to.set_reach(self.letters(&stage) * 1.05);
        drop(screen);
        drop(model);
        self.show_word(app);
        self.run();
        self.start_clock(app);
    }

    fn begin(&self) -> Option<Reader> {
        let (pacing, wpm, ramp, plays) = self.choice.get()?;
        let mut reader = sample::reader(wpm, pacing, ramp)?;
        if !plays {
            reader.jump(1);
        }
        Some(reader)
    }

    /// Only while this window is the one in use: the book must never have to share.
    fn run(&self) {
        // On X11 the keyboard can come back for a moment to a window that has just been closed.
        let on = self.focused.get() && self.ui.window().is_visible() && self.choice.get().is_some_and(|c| c.3);
        if let Some(reader) = &mut *self.reader.borrow_mut() {
            if on && !reader.playing() {
                reader.play(platform::now());
            } else if !on {
                reader.pause();
            }
        }
        if let Some(clock) = &*self.clock.borrow() {
            clock.run(on);
        }
    }

    fn start_clock(self: &Rc<Self>, app: &Rc<App>) {
        if self.clock.borrow().is_some() || !self.focused.get() {
            return;
        }
        let (weak, app): (Weak<SettingsPage>, Weak<App>) = (Rc::downgrade(self), Rc::downgrade(app));
        *self.clock.borrow_mut() = self.ui.window().with_winit_window(|window| {
            Clock::new(window, move |frame| if let (Some(page), Some(app)) = (weak.upgrade(), app.upgrade()) { page.frame(&app, frame) })
        }).flatten();
        self.run();
    }

    fn frame(&self, app: &App, frame: Frame) {
        let ended = {
            let mut reader = self.reader.borrow_mut();
            let Some(reader) = &mut *reader else { return };
            if !reader.tick(frame.shown_at, frame.length) {
                self.ui.global::<Choices>().set_word_shown(!reader.blank(frame.shown_at));
                return;
            }
            reader.at_end() && !reader.playing()
        };
        if ended {
            let mut again = self.begin();
            if let Some(reader) = &mut again {
                reader.play(frame.shown_at);
            }
            *self.reader.borrow_mut() = again;
        }
        self.show_word(app);
    }

    fn stage(&self, text_scale: f32) -> Stage {
        Stage { width: BOX.0, height: BOX.1, density: self.ui.window().scale_factor(), text_scale }
    }

    fn letters(&self, stage: &Stage) -> f32 {
        (LETTERS * stage.text_scale).round()
    }

    fn show_word(&self, app: &App) {
        let (reader, face) = (self.reader.borrow(), self.face.borrow());
        let (Some(reader), Some((_, face))) = (&*reader, &*face) else { return };
        let settings = app.model.borrow().settings().clone();
        let (stage, colours) = (self.stage(settings.text_scale as f32), colours(settings.theme));
        let token = reader.token();
        let word = Word { text: &token.text, anchor: token.anchor_range(), ink: screen::ink(token.tag, &colours), anchor_ink: colours.place };
        let to = self.ui.global::<Choices>();
        let spot = asteria_shell::word::Spot {
            width: stage.width, anchor_x: stage.anchor_x(), centre_y: BOX.1 / 2.0, size: self.letters(&stage), density: stage.density,
        };
        match face.draw(&word, spot) {
            Some(p) => {
                let points = |pixels: f32| pixels / stage.density;
                to.set_word(image(&p));
                to.set_word_x(points(p.left as f32));
                to.set_word_y(points(p.top as f32));
                to.set_word_width(points(p.width as f32));
                to.set_word_height(points(p.height as f32));
            }
            None => to.set_word(slint::Image::default()),
        }
        to.set_word_shown(true);
    }

    /// A small page in each theme's own colours.
    fn draw_themes(&self) -> Vec<Swatch> {
        let face = self.face.borrow();
        let density = self.ui.window().scale_factor();
        ThemeName::ALL.iter().map(|&name| {
            let its = colours(name);
            let word = face.as_ref().and_then(|(_, face)| {
                let word = Word { text: "word", anchor: 1..2, ink: its.text, anchor_ink: its.place };
                face.draw(&word, asteria_shell::word::Spot { width: 200.0, anchor_x: 100.0, centre_y: 20.0, size: 20.0, density })
            });
            let word = word.map_or_else(Drawn::default, |p| Drawn { picture: image(&p), width: p.width as f32 / density, height: p.height as f32 / density });
            let title = match name {
                ThemeName::Mocha => "Mocha",
                ThemeName::Night => "Night",
                ThemeName::Everforest => "Everforest",
                ThemeName::Paper => "Paper",
            };
            Swatch { name: title.into(), page: colour(its.page), word }
        }).collect()
    }
}

/// What a new book would really open at.
fn default_wpm(chosen: Option<i64>, last: i64) -> i64 {
    chosen.unwrap_or(last).clamp(100, 1000)
}

fn index<T: PartialEq>(all: &[T], one: &T) -> i32 {
    all.iter().position(|x| x == one).map_or(-1, |i| i as i32)
}

/// `~` for the home folder.
fn tilde(path: &Path) -> String {
    let home = std::env::home_dir().filter(|h| !h.as_os_str().is_empty());
    match home.and_then(|home| path.strip_prefix(home).ok().map(Path::to_path_buf)) {
        Some(rest) if rest.as_os_str().is_empty() => "~".into(),
        Some(rest) => format!("~/{}", rest.display()),
        None => path.display().to_string(),
    }
}

/// Short enough to fit, by leaving out the middle: a path's ends say the most.
pub fn shorten(text: &str, room: f32, wide: &dyn Fn(&str) -> f32) -> String {
    let letters: Vec<char> = text.chars().collect();
    let cut = |keep: usize| -> String {
        let head = keep.div_ceil(2);
        letters[..head].iter().chain(&['…']).chain(&letters[letters.len() - (keep - head)..]).collect()
    };
    if wide(text) <= room {
        return text.into();
    }
    // Keeping more is always wider, so the most that fits is found by halves.
    let (mut fits, mut spills) = (0, letters.len());
    while spills - fits > 1 {
        let keep = (fits + spills) / 2;
        if wide(&cut(keep)) <= room { fits = keep } else { spills = keep }
    }
    cut(fits)
}

fn connect(app: &Rc<App>, to: &Choices) {
    let with = |act: fn(&Rc<App>)| {
        let weak = Rc::downgrade(app);
        move || if let Some(app) = weak.upgrade() { act(&app) }
    };
    let weak = Rc::downgrade(app);
    to.on_tab_picked(move |tab| if let Some(app) = weak.upgrade() { app.settings_tab(tab) });
    let weak = Rc::downgrade(app);
    to.on_faster(move |by| if let Some(app) = weak.upgrade() {
        let mut model = app.model.borrow_mut();
        let wpm = default_wpm(model.settings().default_wpm, model.progress.wpm) + i64::from(by);
        model.change(|s| s.default_wpm = Some(wpm.clamp(100, 1000)));
        drop(model);
        app.refresh();
    });
    let weak = Rc::downgrade(app);
    to.on_bigger(move |by| if let Some(app) = weak.upgrade() {
        app.model.borrow_mut().change_text(f64::from(by) * TEXT_STEP);
        app.refresh();
    });
    let weak = Rc::downgrade(app);
    to.on_toggled(move |name| if let Some(app) = weak.upgrade() {
        let mut model = app.model.borrow_mut();
        let mut asks = false;
        match name.as_str() {
            "ramp" => model.change(|s| s.ramp_up ^= true),
            "stops" => model.change(|s| s.stops_at_chapter_end ^= true),
            "guides" => model.change(|s| s.guides ^= true),
            "map" => model.toggle_minimap(),
            "hints" => model.change(|s| s.key_hints ^= true),
            "word-only" => model.change(|s| s.word_only ^= true),
            _ => {
                let on = !model.settings().watching;
                asks = model.set_watching(on);
            }
        }
        drop(model);
        if asks { app.choose_watched_folder(true) } else { app.refresh() }
    });
    let weak = Rc::downgrade(app);
    to.on_picked(move |name, i| if let Some(app) = weak.upgrade() {
        let i = i as usize;
        app.model.borrow_mut().change(|s| match name.as_str() {
            "pauses" => s.pauses = PAUSES[i],
            "cards" => s.cards = CARDS[i],
            "idle" => s.idle_minutes = IDLE[i],
            "theme" => s.theme = ThemeName::ALL[i],
            _ => s.font = ReadingFont::ALL[i],
        });
        app.refresh();
    });
    to.on_folder_chosen(with(|app| app.choose_library_folder()));
    to.on_folder_revealed(with(|app| platform::reveal(app.library().books_folder())));
    to.on_folder_reset(with(|app| app.use_library_folder(None)));
    to.on_watched_chosen(with(|app| app.choose_watched_folder(false)));
}
