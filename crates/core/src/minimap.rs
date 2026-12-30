//! Every token of a chapter as a small bar, for the minimap; or as a word in its place, for the page view.
//! Pure: no drawing.

use crate::pack::{Chapter, Tag};
use std::collections::HashMap;
use std::ops::Range;
use std::rc::Rc;

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Rect {
    pub fn right(&self) -> f64 {
        self.x + self.width
    }
    pub fn bottom(&self) -> f64 {
        self.y + self.height
    }
    pub fn center(&self) -> (f64, f64) {
        (self.x + self.width / 2.0, self.y + self.height / 2.0)
    }
    pub fn is_empty(&self) -> bool {
        self.width <= 0.0 || self.height <= 0.0
    }
    pub fn intersects(&self, o: &Rect) -> bool {
        self.x < o.right() && o.x < self.right() && self.y < o.bottom() && o.y < self.bottom()
    }
    pub fn contains(&self, o: &Rect) -> bool {
        self.x <= o.x && self.y <= o.y && self.right() >= o.right() && self.bottom() >= o.bottom()
    }
}

/// The sizes the layout works in: the strip's, or a readable view's.
#[derive(Clone)]
pub struct Metrics {
    pub line_height: f64,
    pub bar_height: f64,
    pub space: f64,
    pub inset: f64,
    /// How wide a word is.
    pub measure: Rc<dyn Fn(&str) -> f64>,
}

/// The strip's values, for the views and tests that draw it.
pub const LINE_HEIGHT: f64 = 3.0;
pub const INSET: f64 = 8.0;

impl Metrics {
    /// A 2 pt bar and a 1 pt gap, one point per Unicode scalar.
    pub fn strip() -> Metrics {
        Metrics { line_height: LINE_HEIGHT, bar_height: 2.0, space: 1.0, inset: INSET, measure: Rc::new(|w| w.chars().count() as f64) }
    }
}

/// No bar is thinner than this.
const MIN_WIDTH: f64 = 1.0;

struct Entry {
    token: usize,
    rect: Rect,
}

pub struct MinimapLayout {
    pub metrics: Metrics,
    pub width: f64,
    pub height: f64,
    chapter: Rc<Chapter>,
    /// Bars in reading order, so also grouped by line and sorted by x within one.
    entries: Vec<Entry>,
    /// `line_start[l]..line_start[l + 1]` are the entries on line `l`; blank lines are empty.
    line_start: Vec<usize>,
    /// Per token: its entries.
    of_token: Vec<Range<usize>>,
    /// For a card, the text each of its entries holds.
    card_text: HashMap<usize, Vec<Range<usize>>>,
    bands: Vec<Rect>,
}

impl MinimapLayout {
    pub fn new(chapter: Rc<Chapter>, width: f64, metrics: Metrics) -> MinimapLayout {
        let Metrics { line_height, bar_height, space, inset, .. } = metrics;
        let measure = metrics.measure.clone();
        let left = inset;
        let right = (width - inset).max(left + 1.0);
        let tokens = &chapter.tokens;

        let mut entries: Vec<Entry> = Vec::with_capacity(tokens.len());
        // Where each line's entries begin. Lines skipped over begin where the next one does.
        let mut line_start: Vec<usize> = Vec::new();
        let mut of_token = Vec::with_capacity(tokens.len());
        let mut card_text = HashMap::new();
        let mut next_paragraph = 0;
        let mut line = 0;
        let mut x = left;
        let mut placed = false; // anything yet
        let mut fresh = false; // a paragraph has begun and nothing of it is placed
        let mut extra_blanks = 0;

        let mut add = |entries: &mut Vec<Entry>, token: usize, line: usize, x: f64, w: f64| {
            while line_start.len() <= line {
                line_start.push(entries.len());
            }
            let width = w.max(MIN_WIDTH).min(right - left);
            entries.push(Entry { token, rect: Rect { x, y: inset + line as f64 * line_height, width, height: bar_height } });
        };

        for (i, token) in tokens.iter().enumerate() {
            while chapter.paragraphs.get(next_paragraph).is_some_and(|p| p.start <= i) {
                fresh = true;
                next_paragraph += 1;
            }
            let first = entries.len();
            if token.tag == Tag::Pause {
                // The chapter-end pause is just the end; any other is a scene break.
                if i + 1 != tokens.len() {
                    extra_blanks += 1;
                }
                of_token.push(first..first);
                continue;
            }
            if fresh {
                if placed {
                    line += 2 + extra_blanks; // end the line, one blank, scene breaks
                }
                x = left;
                fresh = false;
                extra_blanks = 0;
            }
            placed = true;
            if token.tag == Tag::Card {
                // A block: each "\n" line starts a new line, and long ones wrap.
                let mut spans = Vec::new();
                let mut offset = 0;
                for (n, text) in token.text.split('\n').enumerate() {
                    if n > 0 {
                        line += 1;
                    }
                    x = left;
                    let mut bar: Option<(f64, usize)> = None; // where this line's bar and its first word begin
                    let mut to = 0;
                    let mut at = offset;
                    for word in text.split(' ') {
                        let from = at;
                        at += word.len() + 1;
                        if word.is_empty() {
                            continue;
                        }
                        let w = measure(word);
                        if x > left && x + w > right {
                            if let Some((start, begin)) = bar.take() {
                                add(&mut entries, i, line, start, x - space - start);
                                spans.push(begin..to);
                            }
                            line += 1;
                            x = left;
                        }
                        bar.get_or_insert((x, from));
                        to = from + word.len();
                        x += w + space;
                        if w >= right - left {
                            x = right + 1.0; // a huge word fills its line
                        }
                    }
                    if let Some((start, begin)) = bar {
                        add(&mut entries, i, line, start, (x - space).min(right) - start);
                        spans.push(begin..to);
                    }
                    offset += text.len() + 1;
                }
                card_text.insert(i, spans);
                x = right + 1.0; // whatever follows starts on a new line
                of_token.push(first..entries.len());
                continue;
            }
            let w = measure(&token.text);
            if x > left && x + w > right {
                line += 1;
                x = left;
            }
            add(&mut entries, i, line, x, w);
            x += w + if token.glue { 0.0 } else { space };
            if w >= right - left {
                x = right + 1.0;
            }
            of_token.push(first..entries.len());
        }

        let lines = if placed { line + 1 } else { 0 };
        line_start.resize(lines + 1, entries.len());

        let bands = (0..chapter.paragraphs.len())
            .map(|p| {
                let end = chapter.paragraphs.get(p + 1).map_or(tokens.len(), |next| next.start);
                let rects = of_token[chapter.paragraphs[p].start..end].iter().flat_map(|r| &entries[r.clone()]).map(|e| e.rect);
                let (top, bottom) = rects.fold((f64::MAX, f64::MIN), |(t, b), r| (t.min(r.y), b.max(r.bottom())));
                if top <= bottom { Rect { x: 0.0, y: top, width, height: bottom - top } } else { Rect::default() }
            })
            .collect();

        let height = inset * 2.0 + lines as f64 * line_height;
        MinimapLayout { metrics, width, height, chapter, entries, line_start, of_token, card_text, bands }
    }

    pub fn chapter(&self) -> &Rc<Chapter> {
        &self.chapter
    }

    fn lines(&self) -> usize {
        self.line_start.len() - 1
    }

    /// One per line the token covers; none for pauses.
    pub fn rects(&self, token: usize) -> impl ExactSizeIterator<Item = Rect> + '_ {
        let range = self.of_token.get(token).cloned().unwrap_or(0..0);
        self.entries[range].iter().map(|e| e.rect)
    }

    /// The token's whole paragraph at full strip width; empty for a pause on its own.
    pub fn band(&self, token: usize) -> Rect {
        let p = self.chapter.paragraphs.partition_point(|p| p.start <= token);
        self.bands.get(p.saturating_sub(1)).copied().unwrap_or_default()
    }

    /// What the token's nth rect holds: a card's words on that line, else the whole text.
    pub fn text(&self, token: usize, rect: usize) -> &str {
        let Some(t) = self.chapter.tokens.get(token) else { return "" };
        match self.card_text.get(&token).and_then(|spans| spans.get(rect)) {
            Some(span) => &t.text[span.clone()],
            None => &t.text,
        }
    }

    /// The tokens from the first to the last with a rect in the lines from `from` to `to` (in y).
    /// Pauses in between are included; empty when no word is there.
    pub fn tokens_in(&self, from: f64, to: f64) -> Range<usize> {
        let (h, bar, top) = (self.metrics.line_height, self.metrics.bar_height, self.metrics.inset);
        // A line is in the band when its bar overlaps it.
        let lo = (((from - top - bar) / h).floor() + 1.0).max(0.0) as usize;
        let hi = (((to - top) / h).ceil().max(0.0) as usize).min(self.lines());
        if lo >= hi || self.line_start[lo] >= self.line_start[hi] {
            return 0..0;
        }
        self.entries[self.line_start[lo]].token..self.entries[self.line_start[hi] - 1].token + 1
    }

    /// The token under a point, or the nearest one. Never a pause.
    pub fn token_at(&self, x: f64, y: f64) -> usize {
        let lines = self.lines();
        if lines == 0 {
            return 0;
        }
        let empty = |l: usize| self.line_start[l] == self.line_start[l + 1];
        let mut l = ((y - self.metrics.inset) / self.metrics.line_height).floor().clamp(0.0, lines as f64 - 1.0) as usize;
        if empty(l) {
            // A blank line: the nearest line with bars, by distance to its bars.
            let gap = |n: usize| {
                let top = self.metrics.inset + n as f64 * self.metrics.line_height;
                if y < top { top - y } else { (y - (top + self.metrics.bar_height)).max(0.0) }
            };
            let up = (0..l).rfind(|&n| !empty(n));
            let down = (l + 1..lines).find(|&n| !empty(n));
            l = match (up, down) {
                (Some(up), Some(down)) => if gap(up) <= gap(down) { up } else { down },
                (Some(one), None) | (None, Some(one)) => one,
                (None, None) => return 0,
            };
        }
        let mut best = 0;
        let mut best_gap = f64::MAX;
        for entry in &self.entries[self.line_start[l]..self.line_start[l + 1]] {
            let r = entry.rect;
            let gap = if x < r.x { r.x - x } else { (x - r.right()).max(0.0) };
            if gap < best_gap {
                best = entry.token;
                best_gap = gap;
            }
            if gap == 0.0 {
                break;
            }
        }
        best
    }

    /// The least scrolling from `offset` that shows `y` with a margin of min(60, view_height / 4).
    pub fn scroll(offset: f64, y: f64, view_height: f64, content_height: f64) -> f64 {
        let most = content_height - view_height;
        if most <= 0.0 {
            return 0.0;
        }
        let margin = (view_height / 4.0).min(60.0);
        let result = if y - margin < offset {
            y - margin
        } else if y + margin > offset + view_height {
            y + margin - view_height
        } else {
            offset
        };
        result.clamp(0.0, most)
    }
}
