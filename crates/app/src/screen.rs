//! Puts the reader on the screen: works out where things go, draws the word and the text around it, and hands Slint only
//! what changed.

use std::rc::Rc;

use asteria_core::settings::ReadingFont;
use asteria_core::{Reader, Tag, ThemeName, Token};
use asteria_shell::faces::{self, Family, Weight};
use asteria_shell::palette::{self, Palette};
use asteria_shell::text::{Paragraphs, Piece};
use asteria_shell::word::{Others, Picture, Spot, Typeface, Word};
use slint::{ComponentHandle, Image, ModelRc, Rgba8Pixel, SharedPixelBuffer, VecModel};

use crate::map::{self, Map};
use crate::model::Model;
use crate::ui::{Book, CardLine, HintText, Motion, Reading, Theme, Tile};
use crate::wording::{self, BookPlace};
use crate::{peek, platform};

/// Where the guide lines start and how far they go, as shares of the width. The paused text starts there too.
pub const COLUMN: (f32, f32) = (0.12, 0.76);
/// The word's place, as shares of the page.
const ACROSS: f32 = 0.42;
const DOWN: f32 = 0.42;

/// The page's size in points and pixels to a point.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Stage {
    pub width: f32,
    pub height: f32,
    pub density: f32,
    pub text_scale: f32,
}

impl Stage {
    pub fn font_size(&self) -> f32 {
        ((self.width / 13.0).min(self.height / 6.5).clamp(32.0, 110.0) * self.text_scale).round()
    }
    pub fn anchor_x(&self) -> f32 {
        (self.width * ACROSS).round()
    }
    pub fn centre_y(&self) -> f32 {
        // Rounded from the bottom up, as AppKit counts, so half a point falls the same way.
        self.height - (self.height * (1.0 - DOWN)).round()
    }
    /// From the word's middle to each guide line.
    pub fn reach(&self) -> f32 {
        self.font_size() * 1.05
    }
    fn spot(&self) -> Spot {
        Spot { width: self.width, anchor_x: self.anchor_x(), centre_y: self.centre_y(), size: self.font_size(), density: self.density }
    }
}

pub fn colours(theme: ThemeName) -> Palette {
    match theme {
        ThemeName::Mocha => palette::MOCHA,
        ThemeName::Night => palette::NIGHT,
        ThemeName::Everforest => palette::EVERFOREST,
        ThemeName::Paper => palette::PAPER,
    }
}

pub fn family(font: ReadingFont) -> Family {
    match font {
        ReadingFont::Serif => Family::Serif,
        ReadingFont::Sans => Family::Sans,
        ReadingFont::Rounded => Family::Rounded,
    }
}

pub fn colour(hex: u32) -> slint::Color {
    slint::Color::from_argb_encoded(0xFF00_0000 | hex)
}

pub fn image(picture: &Picture) -> Image {
    let mut buffer = SharedPixelBuffer::<Rgba8Pixel>::new(picture.width, picture.height);
    buffer.make_mut_bytes().copy_from_slice(&picture.pixels);
    Image::from_rgba8_premultiplied(buffer)
}

/// The word's ink, by what kind of word it is.
pub fn ink(tag: Tag, colours: &Palette) -> u32 {
    match tag {
        Tag::System => colours.system,
        Tag::Message => colours.message,
        Tag::Title => colours.title,
        _ => colours.text,
    }
}

/// A word's picture and where it goes, in points.
#[derive(Clone)]
struct Shown {
    image: Image,
    x: f32,
    y: f32,
    width: f32,
    height: f32,
}

pub struct Screen {
    pub others: Rc<Others>,
    /// The one big word, the text around it, and the interface's own font for measuring.
    big: Typeface,
    pub page: Rc<Typeface>,
    plain: Typeface,
    pub colours: Palette,
    stage: Option<Stage>,
    word: Option<Token>,
    map: Option<Map>,
    map_height: f64,
    peeked: Option<(Vec<peek::Text>, Stage, bool)>,
    card: Option<(String, Stage)>,
    /// The word after this one, drawn while there was time.
    ahead: Option<(Token, Stage, Option<Shown>)>,
}

impl Screen {
    pub fn new(model: &Model) -> Screen {
        let others = Rc::<Others>::default();
        let family = family(model.settings().font);
        Screen {
            big: faces::open(family, Weight::Medium, &others), page: Rc::new(faces::open(family, Weight::Regular, &others)),
            plain: faces::open(Family::Sans, Weight::Regular, &others), others, colours: colours(model.settings().theme), stage: None,
            word: None, map: None, map_height: 0.0, peeked: None, card: None, ahead: None,
        }
    }

    /// New colours or a new typeface: everything drawn by hand is drawn again.
    /// How wide interface text comes out.
    pub fn plain_width(&self, text: &str, size: f32) -> f32 {
        self.plain.width(text, size)
    }

    pub fn dress(&mut self, model: &Model, ui: &Book) {
        let family = family(model.settings().font);
        self.big = faces::open(family, Weight::Medium, &self.others);
        self.page = Rc::new(faces::open(family, Weight::Regular, &self.others));
        self.colours = colours(model.settings().theme);
        (self.word, self.ahead, self.map, self.peeked, self.card) = (None, None, None, None, None);
        paint(&self.colours, &ui.global::<Theme>());
        ui.global::<Motion>().set_reduced(platform::reduces_motion());
    }

    /// Finds a font for a letter before a word needs it.
    pub fn prepare(&self, letter: char) {
        self.big.prepare(letter.encode_utf8(&mut [0; 4]));
    }

    pub fn map(&mut self) -> Option<&mut Map> {
        self.map.as_mut()
    }

    pub fn resize_map(&mut self, height: f64) {
        self.map_height = height;
        if let Some(map) = &mut self.map {
            map.resize(height);
        }
    }

    /// Everything the reader shows.
    pub fn show(&mut self, model: &Model, ui: &Book, now: f64) {
        let to = ui.global::<Reading>();
        let Some(reader) = &model.reader else {
            (self.word, self.map, self.peeked, self.card) = (None, None, None, None);
            to.set_word(Image::default());
            to.set_map_tiles(ModelRc::default());
            return;
        };
        let settings = model.settings();
        let window = ui.window();
        let (size, density) = (window.size(), window.scale_factor());
        let strip = if model.minimap_visible { map::WIDTH as f32 } else { 0.0 };
        let stage = Stage {
            width: size.width as f32 / density - strip, height: size.height as f32 / density, density, text_scale: settings.text_scale as f32,
        };
        if self.stage != Some(stage) {
            self.stage = Some(stage);
            self.word = None;
            to.set_anchor_x(stage.anchor_x());
            to.set_centre_y(stage.centre_y());
            to.set_reach(stage.reach());
        }
        let playing = reader.playing();
        self.show_word(reader, stage, &to, now);
        self.show_map(model, reader, density, &to);
        to.set_guides(settings.guides);
        to.set_playing(playing);
        to.set_finished(reader.at_end());
        to.set_chapter(crate::shelf::start(&reader.chapter().title).into());
        to.set_time_left(wording::time_left(reader.seconds_left_in_chapter()).into());
        to.set_chapter_fraction(reader.chapter_fraction() as f32);
        to.set_speed(wording::speed(reader.wpm(), reader.slowed()).into());
        to.set_speed_changed(model.speed_changed());
        let dimmed = |level: f32| if !playing { 1.0 } else if settings.word_only { 0.0 } else { level };
        to.set_chrome_opacity(dimmed(0.45));
        to.set_map_opacity(dimmed(0.4));
        self.show_card(reader, stage, &to, now);
        to.set_notice(wording::notice(reader.stop()).into());
        if !playing {
            let place = BookPlace::new(reader);
            to.set_place_long(place.long().into());
            to.set_place_short(place.short().into());
            let hints = if settings.key_hints { self.hints(reader.can_go_back(), stage.width) } else { Vec::new() };
            // A new list is a new row of words to lay out, so only when it's different.
            if !same(&to.get_hints(), &hints) {
                to.set_hints(ModelRc::new(VecModel::from(hints)));
            }
        }
        self.show_peek(reader, stage, settings.key_hints, &to);
        if reader.at_end() && !playing {
            self.show_end(reader, density, &to);
        }
    }

    /// The word, or the gap between two that look the same.
    fn show_word(&mut self, reader: &Reader, stage: Stage, to: &Reading, now: f64) {
        let token = reader.token();
        if self.word.as_ref().is_none_or(|was| !alike(was, token)) {
            let shown = match self.ahead.take() {
                Some((ahead, at, shown)) if at == stage && alike(&ahead, token) => shown,
                _ => self.draw_word(token, stage),
            };
            match &shown {
                Some(word) => {
                    to.set_word(word.image.clone());
                    to.set_word_x(word.x);
                    to.set_word_y(word.y);
                    to.set_word_width(word.width);
                    to.set_word_height(word.height);
                    to.set_word_text(token.text.as_str().into());
                }
                None => {
                    to.set_word(Image::default());
                    to.set_word_text("".into());
                }
            }
            self.word = Some(token.clone());
        }
        to.set_word_shown(!reader.blank(now));
    }

    fn draw_word(&self, token: &Token, stage: Stage) -> Option<Shown> {
        if matches!(token.tag, Tag::Card | Tag::Pause) {
            return None;
        }
        let word = Word { text: &token.text, anchor: token.anchor_range(), ink: ink(token.tag, &self.colours), anchor_ink: self.colours.place };
        let picture = self.big.draw(&word, stage.spot())?;
        let points = |pixels: f32| pixels / stage.density;
        Some(Shown {
            image: image(&picture), x: points(picture.left as f32), y: points(picture.top as f32),
            width: points(picture.width as f32), height: points(picture.height as f32),
        })
    }

    /// For self-tests: a word as it's shown, but black with a pure red letter, at any number of pixels to a point.
    pub fn redrawn(&self, token: &Token, density: f32) -> Option<Picture> {
        let word = Word { text: &token.text, anchor: token.anchor_range(), ink: 0x000000, anchor_ink: 0xFF0000 };
        self.big.draw(&word, Stage { density, ..self.stage? }.spot())
    }

    /// With a frame to spare, draws the word that comes next, so that when it's due it only has to be shown.
    /// Returns whether there was anything to do.
    pub fn look_ahead(&mut self, reader: &Reader) -> bool {
        let Some(stage) = self.stage else { return false };
        let Some(next) = reader.chapter().tokens.get(reader.index() + 1) else { return false };
        if self.ahead.as_ref().is_some_and(|(ahead, at, _)| *at == stage && alike(ahead, next)) {
            return false;
        }
        self.ahead = Some((next.clone(), stage, self.draw_word(next, stage)));
        true
    }

    fn show_map(&mut self, model: &Model, reader: &Reader, density: f32, to: &Reading) {
        to.set_map_shown(model.minimap_visible);
        if !model.minimap_visible {
            return;
        }
        if self.map.as_ref().is_none_or(|map| !Rc::ptr_eq(map.chapter(), reader.chapter())) {
            let map = Map::new(reader.chapter().clone(), self.map_height);
            let tiles: Vec<Tile> = map.draw(&self.colours, f64::from(density)).iter()
                .map(|t| Tile { picture: image(&t.picture), y: t.y as f32, height: t.height as f32 }).collect();
            to.set_map_tiles(ModelRc::new(VecModel::from(tiles)));
            self.map = Some(map);
        }
        let Some(map) = &mut self.map else { return };
        map.go(reader.index());
        let (band, mark) = (map.band(), map.mark());
        to.set_map_offset(map.offset() as f32);
        to.set_band_y(band.y as f32);
        to.set_band_height(band.height as f32);
        to.set_mark_x(mark.x as f32);
        to.set_mark_y(mark.y as f32);
        to.set_mark_width(mark.width as f32);
        to.set_mark_height(mark.height as f32);
    }

    /// The text around the word, below its lower guide line and starting where the line does.
    fn show_peek(&mut self, reader: &Reader, stage: Stage, hints: bool, to: &Reading) {
        let shown = !reader.playing() && !reader.at_end() && reader.token().tag != Tag::Card;
        to.set_peek_shown(shown);
        if !shown {
            return;
        }
        let texts = peek::text(reader);
        if self.peeked.as_ref().is_some_and(|(was, at, h)| *was == texts && *at == stage && *h == hints) {
            return;
        }
        let top = stage.height * DOWN + stage.reach() + 22.0;
        let room = stage.height - top - if hints { 80.0 } else { 56.0 };
        let width = (stage.width * COLUMN.1).min(640.0);
        let lay = |text: &peek::Text| {
            let pieces: Vec<Piece> = text.iter().map(|run| Piece {
                text: run.text.clone(), behind: (run.ink == peek::Ink::Here).then_some((self.colours.place, 77)),
                ink: match run.ink {
                    peek::Ink::Faint => self.colours.faint,
                    peek::Ink::Secondary => self.colours.secondary,
                    peek::Ink::Here => self.colours.text,
                },
            }).collect();
            Paragraphs::new(&self.page, &pieces, 15.0, width, 5.0)
        };
        // The fullest that fits, or as much of the least as does.
        let page = texts.iter().map(lay).find(|page| page.height <= room).or_else(|| texts.last().map(lay));
        let lines = ((room + 5.0) / (self.page.line(15.0).1 + 5.0)).floor().max(0.0);
        if let Some((page, picture)) = page.and_then(|p| { let picture = p.draw(stage.density)?; Some((p, picture)) }) {
            let height = page.height.min(lines * (self.page.line(15.0).1 + 5.0));
            let mut picture = picture;
            let rows = ((height * stage.density) as u32).clamp(1, picture.height);
            picture.pixels.truncate((rows * picture.width * 4) as usize);
            picture.height = rows;
            to.set_peek(image(&picture));
            to.set_peek_x((stage.width * COLUMN.0 * stage.density).round() / stage.density);
            to.set_peek_y((top * stage.density).round() / stage.density);
            to.set_peek_width(picture.width as f32 / stage.density);
            to.set_peek_height(picture.height as f32 / stage.density);
        }
        let said: String = texts.last().into_iter().flatten().map(|run| run.text.as_str()).collect();
        to.set_peek_text(said.into());
        self.peeked = Some((texts, stage, hints));
    }

    fn show_card(&mut self, reader: &Reader, stage: Stage, to: &Reading, now: f64) {
        let token = reader.token();
        let shown = token.tag == Tag::Card;
        if shown {
            if self.card.as_ref().is_none_or(|(text, at)| *text != token.text || *at != stage) {
                let card = lay_card(&token.text, stage, &self.plain);
                to.set_card_title(card.title.into());
                to.set_card_lines(ModelRc::new(VecModel::from(card.lines)));
                to.set_card_size(card.size);
                to.set_card_width(card.width);
                to.set_card_names(card.names);
                to.set_card_lift(card.lift);
                self.card = Some((token.text.clone(), stage));
            }
            self.show_countdown(reader, to, now);
        }
        to.set_card_shown(shown);
    }

    pub fn show_countdown(&self, reader: &Reader, to: &Reading, now: f64) {
        let (fraction, seconds) = reader.card_remaining(now);
        to.set_card_fraction(fraction as f32);
        let said = match () {
            _ if !reader.playing() => "paused".into(),
            _ if reader.waiting() => "space to go on".into(),
            _ if reader.holding() => "held".into(),
            _ => format!("{}s", seconds.ceil()),
        };
        to.set_card_countdown(said.into());
    }

    fn show_end(&self, reader: &Reader, density: f32, to: &Reading) {
        to.set_end_title(crate::shelf::start(&reader.book().title).into());
        let serif = faces::open(Family::Serif, Weight::Medium, &self.others);
        let size = serif.width("The end", 32.0).ceil() + 2.0;
        let words = Paragraphs::new(&serif, &[Piece { text: "The end".into(), ink: self.colours.text, behind: None }], 32.0, size, 0.0);
        if let Some(picture) = words.draw(density) {
            to.set_end_words(image(&picture));
            to.set_end_words_width(picture.width as f32 / density);
            to.set_end_words_height(picture.height as f32 / density);
        }
    }

    /// The keys in one quiet row. Where they don't all fit, the ones needed least go first; it never wraps.
    fn hints(&self, can_go_back: bool, width: f32) -> Vec<HintText> {
        let all = wording::hints(can_go_back);
        let fits = |rank: u8| {
            let row = all.iter().filter(|h| h.rank <= rank);
            let wide: f32 = row.map(|h| self.plain.width(h.keys, 12.0) + 5.0 + self.plain.width(h.does, 12.0) + 16.0).sum();
            wide - 16.0 + 4.0 <= width - 40.0
        };
        let rank = [9, 8, 7, 6, 5, 4].into_iter().find(|&rank| fits(rank)).unwrap_or(2);
        all.iter().filter(|h| h.rank <= rank).map(|h| HintText { keys: h.keys.into(), does: h.does.into() }).collect()
    }
}

/// The same picture on screen.
fn alike(a: &Token, b: &Token) -> bool {
    a.text == b.text && a.tag == b.tag && a.anchor == b.anchor
}

fn same(a: &ModelRc<HintText>, b: &[HintText]) -> bool {
    use slint::Model;
    a.row_count() == b.len() && a.iter().zip(b).all(|(a, b)| a == *b)
}

pub fn paint(colours: &Palette, to: &Theme) {
    to.set_dark(colours.dark);
    to.set_san_francisco(cfg!(target_os = "macos"));
    to.set_page(colour(colours.page));
    to.set_panel(colour(colours.panel));
    to.set_raised(colour(colours.raised));
    to.set_line(colour(colours.line));
    to.set_text(colour(colours.text));
    to.set_secondary(colour(colours.secondary));
    to.set_faint(colour(colours.faint));
    to.set_place(colour(colours.place));
    to.set_system(colour(colours.system));
    to.set_message(colour(colours.message));
    to.set_title(colour(colours.title));
    to.set_error(colour(colours.error));
}

/// A status window, sized to fit.
pub struct CardPage {
    pub title: String,
    pub lines: Vec<CardLine>,
    pub size: f32,
    pub width: f32,
    /// How wide the names of stats are, where they have a column of their own.
    pub names: f32,
    /// Room left under a card that isn't tall, so it sits where the word does.
    pub lift: f32,
}

/// Big windows step down in size until they fit.
pub fn lay_card(text: &str, stage: Stage, face: &Typeface) -> CardPage {
    let all: Vec<&str> = text.split('\n').filter(|l| !l.is_empty()).collect();
    let (title, rest) = (all.first().copied().unwrap_or(""), all.get(1..).unwrap_or(&[]));
    let columns = rest.iter().filter(|line| wording::stat(line).is_some()).count() >= 2;
    let longest = all.iter().map(|l| l.chars().count()).max().unwrap_or(0) as f32;
    let (most, room) = ((stage.width - 80.0).min(620.0), stage.height - 150.0);
    let lay = |size: f32| {
        // Wide enough for its longest line, within reason.
        let width = (longest * size * 0.56 + size * 2.8).clamp(360.0, 620.0).min(most);
        let inner = width - size * 2.8;
        let stats = || rest.iter().filter_map(|line| wording::stat(line)).filter(|_| columns);
        let names = (stats().map(|(name, _)| face.width(name, size)).fold(0.0, f32::max).ceil() + 1.0).min(inner * 0.5);
        let height = |text: &str, size: f32, width: f32| {
            // A little less than there is, so a line Slint breaks sooner is still counted.
            Paragraphs::new(face, &[Piece { text: text.into(), ink: 0, behind: None }], size, width * 0.985, 0.0).height
        };
        let mut tall = size * 2.8 + height(title, size * 1.1, inner) + size * 0.45 + size * 0.4 + 16.0;
        for line in rest {
            tall += size * 0.45 + match wording::stat(line).filter(|_| columns) {
                Some((name, value)) => height(name, size, names).max(height(value, size, inner - names - size)),
                None => height(line, size, inner),
            };
        }
        (size, width, names, tall)
    };
    let lift = stage.height * 0.16;
    let first = lay(18.0);
    let (size, width, names, _) = if first.3 + lift <= room { first } else {
        [18.0, 15.0, 12.5, 10.5].into_iter().map(lay).find(|card| card.3 <= room).unwrap_or_else(|| lay(8.5))
    };
    let lines = rest.iter().map(|line| match wording::stat(line).filter(|_| columns) {
        Some((name, value)) => CardLine { name: name.into(), value: value.into(), text: "".into() },
        None => CardLine { name: "".into(), value: "".into(), text: (*line).into() },
    }).collect();
    CardPage { title: title.into(), lines, size, width, names, lift: if first.3 + lift <= room { lift } else { 0.0 } }
}
