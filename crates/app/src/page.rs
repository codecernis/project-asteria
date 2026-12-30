//! The big page view: the chapter as readable text, scrolled, with the current paragraph and word marked.

use std::cell::RefCell;
use std::collections::BTreeMap;
use std::collections::HashMap;
use std::rc::Rc;

use asteria_core::{Chapter, Metrics, MinimapLayout, Rect, Tag};
use asteria_shell::palette::Palette;
use asteria_shell::text::{Run, draw_runs};
use asteria_shell::word::{Picture, Typeface};

use crate::map::resolve;

const SIZE: f32 = 17.0;
const SPACE: f64 = 5.0;
const LINE: f64 = 26.0;
const BAR: f64 = 22.0;
/// The page is drawn in pieces this tall, a whole number of lines, as they come into view.
const PIECE: f64 = LINE * 12.0;

pub struct Page {
    layout: MinimapLayout,
    face: Rc<Typeface>,
    pub width: f64,
    height: f64,
    offset: f64,
    /// What the band and the red word follow.
    anchor: usize,
}

/// A drawn piece of the page and how far down it goes.
pub struct Piece {
    pub index: usize,
    pub picture: Picture,
    pub y: f64,
}

impl Page {
    pub fn new(chapter: Rc<Chapter>, face: Rc<Typeface>, width: f64, height: f64, token: usize) -> Page {
        // One letter at a time and remembered: measuring whole words would take as long as drawing them.
        let known: RefCell<HashMap<char, f64>> = RefCell::default();
        let measuring = face.clone();
        let measure = Rc::new(move |word: &str| {
            let mut known = known.borrow_mut();
            word.chars().map(|c| *known.entry(c).or_insert_with(|| f64::from(measuring.letters(c.encode_utf8(&mut [0; 4]), SIZE).width))).sum()
        });
        let layout = MinimapLayout::new(chapter, width, Metrics { line_height: LINE, bar_height: BAR, space: SPACE, inset: 28.0, measure });
        let mut page = Page { layout, face, width, height, offset: 0.0, anchor: 0 };
        page.anchor = resolve(page.layout.chapter(), token);
        // The word in the middle, as far as the chapter's ends allow.
        let middle = page.layout.rects(page.anchor).next().map_or(0.0, |r| r.center().1);
        page.scroll_to(middle - height / 2.0);
        page
    }

    pub fn chapter(&self) -> &Rc<Chapter> {
        self.layout.chapter()
    }
    pub fn offset(&self) -> f64 {
        self.offset
    }
    pub fn more_above(&self) -> bool {
        self.offset > 0.5
    }
    pub fn more_below(&self) -> bool {
        self.offset < self.layout.height - self.height - 0.5
    }

    pub fn scroll_to(&mut self, offset: f64) {
        self.offset = offset.clamp(0.0, (self.layout.height - self.height).max(0.0));
    }

    /// Returns the pieces to draw again, if the marked word changed.
    pub fn go(&mut self, token: usize) -> Vec<usize> {
        let next = resolve(self.layout.chapter(), token);
        if next == self.anchor {
            return Vec::new();
        }
        let old = std::mem::replace(&mut self.anchor, next);
        [old, next].iter().flat_map(|&t| self.layout.rects(t).flat_map(|r| [(r.y / PIECE) as usize, (r.bottom() / PIECE) as usize])).collect()
    }

    pub fn pick(&self, x: f64, y: f64) -> usize {
        self.layout.token_at(x, y + self.offset)
    }

    /// The paragraph being read, a little taller than its lines.
    pub fn band(&self) -> Rect {
        let band = self.layout.band(self.anchor);
        if band.is_empty() { band } else { Rect { y: band.y - 2.0, height: band.height + 4.0, ..band } }
    }

    /// The word's boxes, for a self-test to look at.
    pub fn mark(&self) -> Vec<Rect> {
        self.layout.rects(self.anchor).collect()
    }

    /// The pieces in view, then their neighbours, which are next.
    pub fn wanted(&self) -> (std::ops::Range<usize>, Vec<usize>) {
        let count = (self.layout.height / PIECE).ceil().max(1.0) as usize;
        let first = (self.offset / PIECE) as usize;
        let last = (((self.offset + self.height) / PIECE).ceil() as usize).min(count);
        let beside = [last, first.wrapping_sub(1)].into_iter().filter(|&i| i < count).collect();
        (first..last, beside)
    }

    pub fn draw(&self, index: usize, colours: &Palette, density: f64) -> Piece {
        let y = index as f64 * PIECE;
        // Room on both sides of a piece for what hangs over a line: it's drawn on whichever pieces it touches.
        let (width, height) = ((self.width * density).ceil() as u32, (PIECE * density).round() as u32);
        let mut pixels = vec![0u8; (width * height * 4) as usize];
        let (ascent, line) = self.face.line(SIZE);
        // The letters' height in the middle of the line.
        let baseline = (BAR as f32 - line) / 2.0 + ascent;
        let chapter = self.layout.chapter();
        let mut words = Vec::new();
        for i in self.layout.tokens_in(y - LINE, y + PIECE + LINE) {
            let token = &chapter.tokens[i];
            let ink = match token.tag {
                Tag::Pause => continue,
                _ if i == self.anchor => colours.place,
                Tag::Card => colours.system,
                tag => crate::screen::ink(tag, colours),
            };
            for (n, r) in self.layout.rects(i).enumerate() {
                if r.bottom() < y - LINE || r.y > y + PIECE + LINE {
                    continue;
                }
                let first = words.len();
                let mut x = 0.0;
                for word in self.layout.text(i, n).split(' ').filter(|w| !w.is_empty()) {
                    let layout = self.face.letters(word, SIZE);
                    let wide = f64::from(layout.width);
                    words.push((layout, x, (r.y - y) as f32 + baseline, ink, r.x, 1.0f64));
                    x += wide + SPACE;
                }
                // A word wider than its line is squeezed to fit rather than cut.
                let squeeze = (r.width / (x - SPACE).max(1.0)).min(1.0);
                words[first..].iter_mut().for_each(|w| w.5 = squeeze);
            }
        }
        let runs: Vec<Run> = words.iter().map(|(layout, x, baseline, ink, left, squeeze)| Run {
            layout, x: (left + x * squeeze) as f32, baseline: *baseline, ink: *ink, squeeze: *squeeze as f32,
        }).collect();
        draw_runs(&runs, &mut pixels, width, height, density as f32);
        Piece { index, picture: Picture { pixels, width, height, left: 0, top: 0 }, y }
    }
}

/// Pieces already drawn, the nearest few of them.
#[derive(Default)]
pub struct Drawn<T>(pub BTreeMap<usize, T>);

impl<T> Drawn<T> {
    pub fn keep_near(&mut self, near: &std::ops::Range<usize>) {
        self.0.retain(|&i, _| i + 3 >= near.start && i < near.end + 3);
    }
}
