//! Draws one word so that the middle of one letter's ink lands on a set x, wherever that falls between pixels.
//!
//! Slint places text on whole pixels and doesn't say where a letter's ink is, so the word is shaped here, its
//! outlines drawn here, and the app shows the picture. Only the word's own rectangle is drawn, never the window.

use std::cell::{OnceCell, RefCell};
use std::collections::HashMap;
use std::ops::Range;
use std::path::{Path, PathBuf};
use std::rc::Rc;

use harfrust::{Feature, ShapeOptions, ShaperData, ShaperInstance, Tag, UnicodeBuffer};
use skrifa::instance::{Location, Size};
use skrifa::metrics::Metrics;
use skrifa::outline::{DrawSettings, OutlineGlyphCollection, OutlinePen};
use skrifa::string::StringId;
use skrifa::{FontRef, GlyphId, MetadataProvider};
use crate::platform;
use tiny_skia::{FillRule, Mask, PathBuilder, Transform};

/// The least room between a long word and the window's edge, and the smallest it may shrink to fit.
const MARGIN: f32 = 24.0;
const SMALLEST: f32 = 0.3;
/// How many times too wide the word is drawn before it's averaged down.
const WIDE: u32 = 8;

/// A font file, ready to shape and draw. Fonts last as long as the app, so their bytes are never given back.
pub struct Face {
    /// The file it came from, to ask the system what goes with it.
    file: Option<PathBuf>,
    font: FontRef<'static>,
    shaper: ShaperData,
    outlines: OutlineGlyphCollection<'static>,
    weight: f32,
    /// The size last asked for: every word in a row uses the same one.
    sized: RefCell<Option<(f32, Rc<Sized>)>>,
}

struct Sized {
    shaping: ShaperInstance,
    place: Location,
    x_height: f32,
    ascent: f32,
    line: f32,
}

impl Face {
    pub fn open(path: &Path, weight: f32) -> Option<Face> {
        let file = std::fs::File::open(path).ok()?;
        // SAFETY: the file is a system or bundled font, which nothing rewrites in place while the app runs.
        let bytes: &'static [u8] = Box::leak(Box::new(unsafe { memmap2::Mmap::map(&file) }.ok()?));
        let mut face = Self::from_bytes(bytes, 0, weight)?;
        face.file = Some(path.to_path_buf());
        Some(face)
    }

    /// One font out of a file of several, by its PostScript name.
    fn named(file: &platform::FontFile) -> Option<Face> {
        let handle = std::fs::File::open(&file.path).ok()?;
        // SAFETY: as in `open`.
        let bytes: &'static [u8] = Box::leak(Box::new(unsafe { memmap2::Mmap::map(&handle) }.ok()?));
        let index = skrifa::raw::FileRef::new(bytes).ok()?.fonts().flatten().position(|font| {
            font.localized_strings(StringId::POSTSCRIPT_NAME).any(|name| name.chars().eq(file.name.chars()))
        });
        Self::from_bytes(bytes, index.unwrap_or(0) as u32, file.weight.unwrap_or(500.0))
    }

    pub fn from_bytes(bytes: &'static [u8], index: u32, weight: f32) -> Option<Face> {
        let font = FontRef::from_index(bytes, index).ok()?;
        Some(Face { file: None, shaper: ShaperData::new(&font), outlines: font.outline_glyphs(), font, weight, sized: RefCell::new(None) })
    }

    /// What this computer uses for plain text, if it has every letter of a plain English word.
    pub(crate) fn desktop_sans(weight: f32) -> Option<Face> {
        let options = fontique::CollectionOptions { system_fonts: true, ..Default::default() };
        let (mut collection, mut cache) = (fontique::Collection::new(options), fontique::SourceCache::default());
        let mut query = collection.query(&mut cache);
        query.set_families([fontique::QueryFamily::Generic(fontique::GenericFamily::SansSerif)]);
        query.set_attributes(fontique::Attributes { weight: fontique::FontWeight::new(weight), ..Default::default() });
        let mut found = None;
        query.matches_with(|font| {
            // Kept for as long as the app runs, as the other reading fonts are.
            let blob: &'static fontique::Blob<u8> = Box::leak(Box::new(font.blob.clone()));
            found = Face::from_bytes(blob.as_ref(), font.index, weight).filter(|face| ('a'..='z').chain('A'..='Z').all(|c| face.draws(c)));
            if found.is_some() { fontique::QueryStatus::Stop } else { fontique::QueryStatus::Continue }
        });
        found
    }

    fn has(&self, c: char) -> bool {
        self.font.charmap().map(c).is_some_and(|g| g != GlyphId::NOTDEF)
    }

    /// It has the letter and an outline to draw it with. Emoji are pictures, and some of Apple's newest fonts keep
    /// their outlines in a table only macOS reads.
    fn draws(&self, c: char) -> bool {
        self.has(c) && self.font.charmap().map(c).and_then(|g| self.outlines.get(g)).is_some()
    }

    /// The font at a size in points. A font that has cuts for different sizes is given the one made for this size.
    fn at(&self, size: f32) -> Rc<Sized> {
        if let Some((was, sized)) = &*self.sized.borrow() && *was == size {
            return sized.clone();
        }
        let wanted: Vec<(&str, f32)> = vec![("opsz", size), ("wght", self.weight)];
        let place = self.font.axes().location(wanted.iter().copied());
        let shaping = ShaperInstance::from_coords(&self.font, place.coords().iter().copied());
        let metrics = Metrics::new(&self.font, Size::new(size), &place);
        let sized = Rc::new(Sized { shaping, x_height: metrics.x_height.unwrap_or(size * 0.5), ascent: metrics.ascent,
            line: metrics.ascent - metrics.descent + metrics.leading, place });
        *self.sized.borrow_mut() = Some((size, sized.clone()));
        sized
    }
}

/// A reading font, and whatever this computer has for the letters it lacks.
pub struct Typeface {
    main: Rc<Face>,
    others: Rc<Others>,
}

/// Fonts found on this computer for letters the reading font lacks. Looking is slow, so what's found is kept.
#[derive(Default)]
pub struct Others {
    fonts: OnceCell<RefCell<(fontique::Collection, fontique::SourceCache)>>,
    by_letter: RefCell<HashMap<(Option<PathBuf>, char), Option<Rc<Face>>>>,
    by_name: RefCell<HashMap<String, Option<Rc<Face>>>>,
    by_file: RefCell<HashMap<(fontique::FamilyId, usize), Option<Rc<Face>>>>,
}

impl Others {
    /// Families worth asking first: symbols and stars turn up in status windows, and no script leads to them.
    const SYMBOLS: [&str; 6] =
        ["Apple Symbols", "Zapf Dingbats", "Noto Sans Symbols2", "Noto Sans Symbols", "DejaVu Sans", "Arial Unicode MS"];

    fn find(&self, c: char, main: &Face) -> Option<Rc<Face>> {
        let key = (main.file.clone(), c);
        if let Some(found) = self.by_letter.borrow().get(&key) {
            return found.clone();
        }
        let found = self.ask(c, main).or_else(|| self.look(c));
        self.by_letter.borrow_mut().insert(key, found.clone());
        found
    }

    /// What the system would use itself, where it can say.
    fn ask(&self, c: char, main: &Face) -> Option<Rc<Face>> {
        let file = platform::stand_in(main.file.as_ref()?, main.weight, c)?;
        let mut named = self.by_name.borrow_mut();
        let face = named.entry(file.name.clone()).or_insert_with(|| Face::named(&file).map(Rc::new)).clone();
        face.filter(|face| face.draws(c))
    }

    fn look(&self, c: char) -> Option<Rc<Face>> {
        let fonts = self.fonts.get_or_init(|| {
            let options = fontique::CollectionOptions { system_fonts: true, ..Default::default() };
            RefCell::new((fontique::Collection::new(options), fontique::SourceCache::default()))
        });
        let (collection, cache) = &mut *fonts.borrow_mut();
        let mut query = collection.query(cache);
        query.set_families(Self::SYMBOLS.iter().map(|&name| fontique::QueryFamily::Named(name)));
        query.set_attributes(fontique::Attributes { weight: fontique::FontWeight::MEDIUM, ..Default::default() });
        query.set_fallbacks(script(c));
        let mut out = None;
        query.matches_with(|font| {
            if font.charmap().and_then(|map| map.map(c)).is_none_or(|glyph| glyph == 0) {
                return fontique::QueryStatus::Continue;
            }
            let face = self.by_file.borrow_mut().entry(font.family).or_insert_with(|| {
                let blob: &'static fontique::Blob<u8> = Box::leak(Box::new(font.blob.clone()));
                Face::from_bytes(blob.as_ref(), font.index, 500.0).map(Rc::new)
            }).clone();
            out = face.filter(|face| face.draws(c));
            if out.is_some() { fontique::QueryStatus::Stop } else { fontique::QueryStatus::Continue }
        });
        out
    }
}

/// The scripts likely in a translated webnovel. The rest get whatever covers symbols.
fn script(c: char) -> fontique::Script {
    fontique::Script::from_bytes(match u32::from(c) {
        0x0370..=0x03FF | 0x1F00..=0x1FFF => *b"Grek",
        0x0400..=0x052F => *b"Cyrl",
        0x0590..=0x05FF => *b"Hebr",
        0x0600..=0x06FF => *b"Arab",
        0x0900..=0x097F => *b"Deva",
        0x0E00..=0x0E7F => *b"Thai",
        0x3040..=0x30FF => *b"Hira",
        0x1100..=0x11FF | 0xAC00..=0xD7AF => *b"Hang",
        0x2E80..=0x9FFF | 0xF900..=0xFAFF | 0x20000..=0x3FFFF => *b"Hani",
        _ => *b"Latn",
    })
}

/// A word, with the letter that must not move and the colours to draw both in.
pub struct Word<'a> {
    pub text: &'a str,
    /// Bytes of `text`.
    pub anchor: Range<usize>,
    pub ink: u32,
    pub anchor_ink: u32,
}

/// Where it goes, in points from the window's top left. `density` is pixels to a point.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Spot {
    pub width: f32,
    pub anchor_x: f32,
    pub centre_y: f32,
    pub size: f32,
    pub density: f32,
}

/// Colours with transparency already multiplied in, and where the picture's corner goes, in whole pixels.
#[derive(Clone, Debug, PartialEq)]
pub struct Picture {
    pub pixels: Vec<u8>,
    pub width: u32,
    pub height: u32,
    pub left: i32,
    pub top: i32,
}

/// One letter of a laid-out word, in points from the start of the baseline.
pub struct Glyph {
    pub x: f32,
    pub anchor: bool,
    id: GlyphId,
    y: f32,
    face: Rc<Face>,
}

pub struct Layout {
    pub glyphs: Vec<Glyph>,
    pub width: f32,
    /// The middle of the anchor letter's ink.
    pub anchor: f32,
    pub x_height: f32,
    size: f32,
}

impl Typeface {
    pub fn new(main: Face, others: Rc<Others>) -> Self {
        Typeface { main: Rc::new(main), others }
    }

    /// Every letter is in the reading font itself.
    pub fn covers(&self, text: &str) -> bool {
        text.chars().all(|c| self.main.has(c))
    }

    /// Finds fonts for any letters the reading font lacks, before a word needs them on time.
    pub fn prepare(&self, text: &str) {
        for c in text.chars().filter(|&c| !c.is_ascii() && !self.main.has(c)) {
            self.others.find(c, &self.main);
        }
    }

    /// From the top of a line of text to its baseline, and to the top of the next.
    pub fn line(&self, size: f32) -> (f32, f32) {
        let sized = self.main.at(size);
        (sized.ascent, sized.line)
    }

    pub fn width(&self, text: &str, size: f32) -> f32 {
        self.layout(text, &(0..0), size).width
    }

    pub fn layout(&self, text: &str, anchor: &Range<usize>, size: f32) -> Layout {
        self.shape(text, anchor, size, true)
    }

    /// Each letter at its own width, however it sits beside the next, so a word is as wide as its letters added up.
    pub fn letters(&self, text: &str, size: f32) -> Layout {
        self.shape(text, &(0..0), size, false)
    }

    fn shape(&self, text: &str, anchor: &Range<usize>, size: f32, kerned: bool) -> Layout {
        let mut glyphs = Vec::new();
        let mut at = 0.0;
        for (face, range) in self.spans(text) {
            let sized = face.at(size);
            let shaper = face.shaper.shaper(&face.font).instance(Some(&sized.shaping)).build();
            let mut buffer = UnicodeBuffer::new();
            buffer.push_str(&text[range.clone()]);
            buffer.guess_segment_properties();
            // A ligature would fuse the anchor letter with its neighbour.
            let off = |tag: &[u8; 4]| Feature::new(Tag::new(tag), 0, ..);
            let features = [off(b"liga"), off(b"clig"), off(b"dlig"), off(b"kern")];
            let features = if kerned { &features[..3] } else { &features };
            let shaped = shaper.shape(buffer, ShapeOptions::new().features(features).point_size(Some(size)));
            let unit = size / shaper.units_per_em() as f32;
            for (info, place) in shaped.glyph_infos().iter().zip(shaped.glyph_positions()) {
                let byte = range.start + info.cluster as usize;
                glyphs.push(Glyph {
                    x: at + place.x_offset as f32 * unit, y: place.y_offset as f32 * unit,
                    id: GlyphId::new(info.glyph_id), anchor: anchor.contains(&byte), face: face.clone(),
                });
                at += place.x_advance as f32 * unit;
            }
        }
        let mut out = Layout { glyphs, width: at, anchor: 0.0, x_height: self.main.at(size).x_height, size };
        // Centre on the letter's ink, not the room it takes: "i" and "W" then line up alike.
        let mut ink: Option<(f32, f32)> = None;
        for glyph in out.glyphs.iter().filter(|g| g.anchor) {
            if let Some(bounds) = out.path(glyph, 1.0, 0.0, 0.0).and_then(|p| p.compute_tight_bounds()) {
                let (from, to) = ink.unwrap_or((f32::MAX, f32::MIN));
                ink = Some((from.min(bounds.left()), to.max(bounds.right())));
            }
        }
        out.anchor = match ink {
            Some((from, to)) => (from + to) / 2.0,
            None => out.glyphs.iter().find(|g| g.anchor).map_or(0.0, |g| g.x),
        };
        out
    }

    /// Nothing to draw, a word of spaces say, is `None`.
    pub fn draw(&self, word: &Word, spot: Spot) -> Option<Picture> {
        let layout = self.layout(word.text, &word.anchor, spot.size);
        // A long word shrinks around the anchor, which stays where it is.
        let left = (spot.anchor_x - MARGIN) / layout.anchor.max(1.0);
        let right = (spot.width - spot.anchor_x - MARGIN) / (layout.width - layout.anchor).max(1.0);
        let scale = left.min(right).min(1.0).max(SMALLEST) * spot.density;
        let x = spot.anchor_x * spot.density - layout.anchor * scale;
        let y = spot.centre_y * spot.density + layout.x_height / 2.0 * scale;

        let mut paths = Vec::with_capacity(layout.glyphs.len());
        for anchor in [false, true] {
            for glyph in layout.glyphs.iter().filter(|g| g.anchor == anchor) {
                if let Some(path) = layout.path(glyph, scale, x, y) {
                    paths.push((path, anchor));
                }
            }
        }
        // No wider than the window, whatever the word.
        let edge = (spot.width * spot.density).ceil();
        let bounds = paths.iter().map(|(p, _)| p.bounds()).fold(None, |all: Option<[f32; 4]>, b| {
            let [l, t, r, d] = all.unwrap_or([f32::MAX, f32::MAX, f32::MIN, f32::MIN]);
            Some([l.min(b.left()), t.min(b.top()), r.max(b.right()), d.max(b.bottom())])
        })?;
        let (left, top) = (bounds[0].max(0.0).floor() - 1.0, bounds[1].floor() - 1.0);
        let (right, bottom) = (bounds[2].min(edge).ceil() + 1.0, bounds[3].ceil() + 1.0);
        let (width, height) = ((right - left).max(1.0) as u32, (bottom - top).max(1.0) as u32);
        // tiny-skia puts an edge on the nearest quarter of a pixel, which would shake the letter on an ordinary screen.
        // Drawn wide and averaged down, it's a thirty-second.
        let cover = |anchor: bool| cover(paths.iter().filter(|(_, red)| *red == anchor).map(|(path, _)| path), (left, top), (width, height), WIDE);
        let (plain, red) = (cover(false)?, cover(true)?);
        let mut pixels = Vec::with_capacity(plain.len() * 4);
        for (&plain, &red) in plain.iter().zip(&red) {
            // The anchor over the rest, each colour already times how much it covers.
            let under = u32::from(plain) * (255 - u32::from(red)) / 255;
            let part = |shift: u32| (((word.ink >> shift & 0xFF) * under + (word.anchor_ink >> shift & 0xFF) * u32::from(red) + 127) / 255) as u8;
            pixels.extend([part(16), part(8), part(0), (under + u32::from(red)) as u8]);
        }
        Some(Picture { pixels, width, height, left: left as i32, top: top as i32 })
    }

    /// The text cut wherever its font changes. A mark stays with the letter it sits on.
    fn spans(&self, text: &str) -> Vec<(Rc<Face>, Range<usize>)> {
        let mut out: Vec<(Rc<Face>, Range<usize>)> = Vec::new();
        for (at, c) in text.char_indices() {
            let end = at + c.len_utf8();
            let face = if c.is_ascii() || self.main.has(c) { self.main.clone() } else {
                match out.last() {
                    Some((face, _)) if is_mark(c) || face.has(c) => face.clone(),
                    _ => self.others.find(c, &self.main).unwrap_or_else(|| self.main.clone()),
                }
            };
            match out.last_mut() {
                Some((last, range)) if Rc::ptr_eq(last, &face) => range.end = end,
                _ => out.push((face, at..end)),
            }
        }
        out
    }
}

/// How much of each pixel these shapes cover. Drawn `wide` times too wide and averaged down, for finer edges.
pub(crate) fn cover<'a>(paths: impl Iterator<Item = &'a tiny_skia::Path>, corner: (f32, f32), size: (u32, u32), wide: u32) -> Option<Vec<u8>> {
    let mut mask = Mask::new(size.0.checked_mul(wide)?, size.1)?;
    let place = Transform::from_translate(-corner.0, -corner.1).post_scale(wide as f32, 1.0);
    for path in paths {
        mask.fill_path(path, FillRule::Winding, true, place);
    }
    let average = |part: &[u8]| ((part.iter().map(|&c| u32::from(c)).sum::<u32>() + wide / 2) / wide) as u8;
    Some(mask.data().chunks_exact(wide as usize).map(average).collect())
}

fn is_mark(c: char) -> bool {
    matches!(u32::from(c), 0x0300..=0x036F | 0x1AB0..=0x1AFF | 0x1DC0..=0x1DFF | 0x20D0..=0x20FF | 0xFE00..=0xFE0F | 0x200D)
}

impl Layout {
    /// A letter's outline at `scale` pixels to a point, with the baseline starting at x, y. The y axis points down.
    pub(crate) fn path(&self, glyph: &Glyph, scale: f32, x: f32, y: f32) -> Option<tiny_skia::Path> {
        let sized = glyph.face.at(self.size);
        let mut pen = Pen { path: PathBuilder::new(), x: x + glyph.x * scale, y: y - glyph.y * scale };
        let settings = DrawSettings::unhinted(Size::new(self.size * scale), &sized.place);
        glyph.face.outlines.get(glyph.id)?.draw(settings, &mut pen).ok()?;
        pen.path.finish()
    }
}

struct Pen {
    path: PathBuilder,
    x: f32,
    y: f32,
}

impl OutlinePen for Pen {
    fn move_to(&mut self, x: f32, y: f32) {
        self.path.move_to(self.x + x, self.y - y);
    }
    fn line_to(&mut self, x: f32, y: f32) {
        self.path.line_to(self.x + x, self.y - y);
    }
    fn quad_to(&mut self, a: f32, b: f32, x: f32, y: f32) {
        self.path.quad_to(self.x + a, self.y - b, self.x + x, self.y - y);
    }
    fn curve_to(&mut self, a: f32, b: f32, c: f32, d: f32, x: f32, y: f32) {
        self.path.cubic_to(self.x + a, self.y - b, self.x + c, self.y - d, self.x + x, self.y - y);
    }
    fn close(&mut self) {
        self.path.close();
    }
}
