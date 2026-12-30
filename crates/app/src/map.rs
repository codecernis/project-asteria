//! The strip beside the page: the whole chapter as bars, scrolled to keep the word being read in sight.

use std::rc::Rc;

use asteria_core::{Chapter, Metrics, MinimapLayout, Rect, Tag};
use asteria_shell::bars::{self, Bar};
use asteria_shell::palette::Palette;
use asteria_shell::word::Picture;

pub const WIDTH: f64 = 110.0;
/// A graphics card has a longest picture, and a chapter can be longer. In points, a whole number of lines.
const TILE: f64 = 3000.0;

/// Part of the chapter's picture and how far down it goes.
pub struct Tile {
    pub picture: Picture,
    pub y: f64,
    pub height: f64,
}

pub struct Map {
    layout: MinimapLayout,
    height: f64,
    offset: f64,
    /// What the band and the mark follow: the word being read, or the one before it while resting on a pause.
    anchor: usize,
    /// The button is down: the strip stays put, so the word under the pointer is the one picked.
    dragging: bool,
}

impl Map {
    pub fn new(chapter: Rc<Chapter>, height: f64) -> Map {
        Map { layout: MinimapLayout::new(chapter, WIDTH, Metrics::strip()), height, offset: 0.0, anchor: 0, dragging: false }
    }

    pub fn chapter(&self) -> &Rc<Chapter> {
        self.layout.chapter()
    }

    pub fn offset(&self) -> f64 {
        self.offset
    }

    pub fn resize(&mut self, height: f64) {
        self.height = height;
        self.follow();
    }

    /// Shows where the reader is.
    pub fn go(&mut self, token: usize) {
        self.anchor = resolve(self.chapter(), token);
        if !self.dragging {
            self.follow();
        }
    }

    fn follow(&mut self) {
        // Made before its window is laid out. Scrolling for no height at all would leave it further down than it need be.
        if self.height <= 0.0 {
            return;
        }
        let Some(bar) = self.layout.rects(self.anchor).next() else { return };
        self.offset = MinimapLayout::scroll(self.offset, bar.center().1, self.height, self.layout.height);
    }

    /// The word at a point on the strip. From the first of these to `release`, it doesn't scroll.
    pub fn pick(&mut self, x: f64, y: f64) -> usize {
        self.dragging = true;
        self.layout.token_at(x, y + self.offset)
    }

    pub fn release(&mut self) {
        self.dragging = false;
        self.follow();
    }

    /// The paragraph being read, a point taller than its bars.
    pub fn band(&self) -> Rect {
        let band = self.layout.band(self.anchor);
        if band.is_empty() { band } else { Rect { y: band.y - 1.0, height: band.height + 2.0, ..band } }
    }

    /// The word's bar grown by a point, and at least 4 wide. A status window is marked on its first line only, or it
    /// would be one red block.
    pub fn mark(&self) -> Rect {
        let Some(bar) = self.layout.rects(self.anchor).next() else { return Rect { x: 0.0, y: 0.0, width: 0.0, height: 0.0 } };
        let width = (bar.width + 2.0).max(4.0);
        Rect { x: bar.x + bar.width / 2.0 - width / 2.0, y: bar.y - 1.0, width, height: bar.height + 2.0 }
    }

    /// Every bar, drawn once for a chapter. Reading and scrolling only move it.
    pub fn draw(&self, colours: &Palette, density: f64) -> Vec<Tile> {
        let count = (self.layout.height / TILE).ceil().max(1.0) as usize;
        let mut parts: Vec<Vec<Bar>> = vec![Vec::new(); count];
        for (i, token) in self.chapter().tokens.iter().enumerate() {
            let ink = match token.tag {
                Tag::System | Tag::Card => colours.system,
                Tag::Message => colours.message,
                Tag::Title => colours.title,
                _ => colours.secondary,
            };
            for r in self.layout.rects(i) {
                let part = ((r.y / TILE) as usize).min(count - 1);
                parts[part].push(Bar { x: r.x, y: r.y - part as f64 * TILE, width: r.width, height: r.height, ink });
            }
        }
        parts.into_iter().enumerate().map(|(i, bars)| {
            let (y, height) = (i as f64 * TILE, (self.layout.height - i as f64 * TILE).min(TILE));
            let picture = bars::draw(bars.into_iter(), WIDTH, height, density);
            Tile { y, height: f64::from(picture.height) / density, picture }
        }).collect()
    }
}

/// Pauses have no bars, so they borrow the nearest earlier word, or the first one.
pub fn resolve(chapter: &Chapter, token: usize) -> usize {
    let tokens = &chapter.tokens;
    if tokens.get(token).is_none_or(|t| t.tag != Tag::Pause) {
        return token;
    }
    let word = |t: &asteria_core::Token| t.tag != Tag::Pause;
    tokens[..=token].iter().rposition(word).or_else(|| tokens.iter().position(word)).unwrap_or(token)
}
