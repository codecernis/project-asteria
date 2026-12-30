//! A few paragraphs of text drawn as a picture: words in different colours, some with a mark behind them, wrapped to a
//! width. Slint's own text has one colour and won't say which words fit.

use crate::word::{Layout, Picture, Typeface, cover};

/// Text in one colour, 0xRRGGBB. Breaks may fall inside it at any space.
#[derive(Clone, Debug, PartialEq)]
pub struct Piece {
    pub text: String,
    pub ink: u32,
    /// A colour behind it, and how strong, up to 255.
    pub behind: Option<(u32, u8)>,
}

pub struct Paragraphs {
    words: Vec<Placed>,
    pub width: f32,
    pub height: f32,
    ascent: f32,
    line: f32,
    gap: f32,
    size: f32,
    broken: bool,
}

/// No page shows more of one word than this many lines of it.
const PARTS: usize = 40;

/// As many letters as fit in `width`, and at least one, so it always ends.
fn head(face: &Typeface, text: &str, size: f32, width: f32) -> usize {
    let ends: Vec<usize> = text.char_indices().map(|(i, c)| i + c.len_utf8()).take(400).collect();
    ends[ends.partition_point(|&end| face.width(&text[..end], size) <= width).max(1) - 1]
}

struct Placed {
    text: String,
    layout: Layout,
    x: f32,
    line: usize,
    ink: u32,
    behind: Option<(u32, u8)>,
}

impl Paragraphs {
    /// Everything's in points. `gap` is extra room between lines.
    pub fn new(face: &Typeface, pieces: &[Piece], size: f32, width: f32, gap: f32) -> Self {
        let (ascent, tall) = face.line(size);
        let space = face.width(" ", size);
        let mut out = Paragraphs { words: Vec::new(), width, height: 0.0, ascent, line: tall + gap, gap, size, broken: false };
        let (mut x, mut line) = (0.0f32, 0);
        // The word being put together, which may change colour part way: a quote mark, then the word that's marked.
        let mut word: Vec<Placed> = Vec::new();
        let mut end = |word: &mut Vec<Placed>, x: &mut f32, line: &mut usize| {
            let wide: f32 = word.iter().map(|p| p.layout.width).sum();
            if *x > 0.0 && *x + wide > width {
                (*x, *line) = (0.0, *line + 1);
            }
            if wide > width {
                // Wider than the page: it's broken wherever it has to be.
                out.broken = true;
                for part in word.drain(..) {
                    let mut rest = part.text.as_str();
                    for _ in 0..PARTS {
                        if rest.is_empty() {
                            break;
                        }
                        let mut end = head(face, rest, size, width - *x);
                        if *x > 0.0 && face.width(&rest[..end], size) > width - *x {
                            (*x, *line) = (0.0, *line + 1);
                            end = head(face, rest, size, width);
                        }
                        let layout = face.layout(&rest[..end], &(0..0), size);
                        let from = *x;
                        *x += layout.width;
                        out.words.push(Placed { text: rest[..end].into(), layout, x: from, line: *line, ink: part.ink, behind: part.behind });
                        rest = &rest[end..];
                    }
                }
                return;
            }
            for mut part in word.drain(..) {
                (part.x, part.line) = (*x, *line);
                *x += part.layout.width;
                out.words.push(part);
            }
        };
        for piece in pieces {
            for part in piece.text.split_inclusive([' ', '\n']) {
                let bare = part.trim_end_matches([' ', '\n']);
                if !bare.is_empty() {
                    word.push(Placed { text: bare.into(), layout: face.layout(bare, &(0..0), size), x: 0.0, line: 0, ink: piece.ink, behind: piece.behind });
                }
                if part.ends_with(' ') {
                    end(&mut word, &mut x, &mut line);
                    x += space;
                } else if part.ends_with('\n') {
                    end(&mut word, &mut x, &mut line);
                    (x, line) = (0.0, line + 1);
                }
            }
        }
        end(&mut word, &mut x, &mut line);
        out.height = (line + 1) as f32 * out.line - gap;
        out
    }

    pub fn lines(&self) -> usize {
        self.words.last().map_or(0, |w| w.line + 1)
    }

    /// Cuts it off after this many lines, with "…" where the rest would be.
    pub fn at_most(mut self, face: &Typeface, lines: usize) -> Self {
        if self.lines() <= lines || lines == 0 {
            return self;
        }
        let cut = self.words.iter().position(|w| w.line == lines - 1).unwrap_or(0);
        let rest = self.words.split_off(cut);
        let whole = rest.iter().map(|w| w.text.as_str()).collect::<Vec<_>>().join(" ");
        let fits = |text: &str| face.width(text, self.size) <= self.width;
        let short = |end: usize| format!("{}…", whole[..end].trim_end());
        let ends: Vec<usize> = whole.char_indices().map(|(i, _)| i).collect();
        // Longer is always wider, so the last that fits is found by halves.
        let end = ends[ends.partition_point(|&end| fits(&short(end))).saturating_sub(1)];
        let text = short(end);
        let layout = face.layout(&text, &(0..0), self.size);
        self.words.push(Placed { text, layout, x: 0.0, line: lines - 1, ink: rest[0].ink, behind: None });
        self.height = lines as f32 * self.line - self.gap;
        self
    }

    /// Each line in the middle.
    pub fn centred(mut self) -> Self {
        for line in 0..self.lines() {
            let on = |w: &&mut Placed| w.line == line;
            let end = self.words.iter().filter(|w| w.line == line).map(|w| w.x + w.layout.width).fold(0.0, f32::max);
            self.words.iter_mut().filter(on).for_each(|w| w.x += (self.width - end) / 2.0);
        }
        self
    }

    /// Whether a word was wider than the page.
    pub fn spills(&self) -> bool {
        self.broken
    }

    /// The top left corner is at 0, 0. `None` if there's nothing to draw.
    pub fn draw(&self, density: f32) -> Option<Picture> {
        let (width, height) = ((self.width * density).ceil() as u32, (self.height * density).ceil() as u32);
        let mut pixels = vec![0u8; (width as usize).checked_mul(height as usize)?.checked_mul(4)?];
        for word in &self.words {
            let Some((ink, strength)) = word.behind else { continue };
            let across = |x: f32| ((x * density).round().max(0.0) as u32).min(width);
            let top = (word.line as f32 * self.line * density).round() as u32;
            let bottom = (top + ((self.line - self.gap) * density).round() as u32).min(height);
            for y in top..bottom {
                for x in across(word.x - 1.0)..across(word.x + word.layout.width + 1.0) {
                    put(&mut pixels, (y * width + x) as usize * 4, ink, u32::from(strength));
                }
            }
        }
        let runs: Vec<Run> = self.words.iter().map(|word| Run {
            layout: &word.layout, x: word.x, baseline: word.line as f32 * self.line + self.ascent, ink: word.ink, squeeze: 1.0,
        }).collect();
        draw_runs(&runs, &mut pixels, width, height, density)?;
        Some(Picture { pixels, width, height, left: 0, top: 0 })
    }
}

/// A word in its place, in points.
pub struct Run<'a> {
    pub layout: &'a Layout,
    pub x: f32,
    pub baseline: f32,
    pub ink: u32,
    /// Less than 1 makes it narrower, to fit.
    pub squeeze: f32,
}

fn put(pixels: &mut [u8], at: usize, ink: u32, cover: u32) {
    for (k, shift) in [16, 8, 0].into_iter().enumerate() {
        let under = u32::from(pixels[at + k]) * (255 - cover);
        pixels[at + k] = (((ink >> shift & 0xFF) * cover + under + 127) / 255) as u8;
    }
    pixels[at + 3] = (cover + (u32::from(pixels[at + 3]) * (255 - cover) + 127) / 255) as u8;
}

/// How far macOS moves a light letter's edge outwards, in points. Light on dark looks thinner than it is, and AppKit makes up
/// for it, so without this a page looks lighter than the Swift app's.
const SWELL: f32 = 0.19;

fn is_light(ink: u32) -> bool {
    let part = |shift: u32| (ink >> shift & 0xFF) as f32;
    part(16) * 0.3 + part(8) * 0.6 + part(0) * 0.1 > 128.0
}

/// Draws words over what's there, one colour at a time.
pub fn draw_runs(runs: &[Run], pixels: &mut [u8], width: u32, height: u32, density: f32) -> Option<()> {
    let mut inks: Vec<u32> = runs.iter().map(|r| r.ink).collect();
    inks.sort_unstable();
    inks.dedup();
    for ink in inks {
        let paths: Vec<_> = runs.iter().filter(|r| r.ink == ink).flat_map(|run| {
            run.layout.glyphs.iter().filter_map(move |glyph| {
                let path = run.layout.path(glyph, density, 0.0, run.baseline * density)?;
                path.transform(tiny_skia::Transform::from_scale(run.squeeze, 1.0).post_translate(run.x * density, 0.0))
            })
        }).collect();
        let swell = tiny_skia::Stroke { width: SWELL * 2.0 * density, line_join: tiny_skia::LineJoin::Round, ..Default::default() };
        let edges: Vec<_> = if is_light(ink) { paths.iter().filter_map(|p| p.stroke(&swell, 1.0)).collect() } else { Vec::new() };
        for (i, c) in cover(paths.iter().chain(&edges), (0.0, 0.0), (width, height), 2)?.into_iter().enumerate() {
            if c > 0 {
                put(pixels, i * 4, ink, u32::from(c));
            }
        }
    }
    Some(())
}
