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
}

struct Placed {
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
        let mut out = Paragraphs { words: Vec::new(), width, height: 0.0, ascent, line: tall + gap };
        let (mut x, mut line) = (0.0f32, 0);
        // The word being put together, which may change colour part way: a quote mark, then the word that's marked.
        let mut word: Vec<Placed> = Vec::new();
        let mut end = |word: &mut Vec<Placed>, x: &mut f32, line: &mut usize| {
            let wide: f32 = word.iter().map(|p| p.layout.width).sum();
            if *x > 0.0 && *x + wide > width {
                (*x, *line) = (0.0, *line + 1);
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
                    word.push(Placed { layout: face.layout(bare, &(0..0), size), x: 0.0, line: 0, ink: piece.ink, behind: piece.behind });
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

    /// The top left corner is at 0, 0. `None` if there's nothing to draw.
    pub fn draw(&self, density: f32) -> Option<Picture> {
        let (width, height) = ((self.width * density).ceil() as u32, (self.height * density).ceil() as u32);
        let mut pixels = vec![0u8; (width as usize).checked_mul(height as usize)?.checked_mul(4)?];
        let mut put = |at: usize, ink: u32, cover: u32| {
            for (k, shift) in [16, 8, 0].into_iter().enumerate() {
                let under = u32::from(pixels[at + k]) * (255 - cover);
                pixels[at + k] = (((ink >> shift & 0xFF) * cover + under + 127) / 255) as u8;
            }
            pixels[at + 3] = (cover + (u32::from(pixels[at + 3]) * (255 - cover) + 127) / 255) as u8;
        };
        for word in &self.words {
            let Some((ink, strength)) = word.behind else { continue };
            let across = |x: f32| ((x * density).round().max(0.0) as u32).min(width);
            let top = (word.line as f32 * self.line * density).round() as u32;
            let bottom = (top + (self.line * density).round() as u32).min(height);
            for y in top..bottom {
                for x in across(word.x - 1.0)..across(word.x + word.layout.width + 1.0) {
                    put((y * width + x) as usize * 4, ink, u32::from(strength));
                }
            }
        }
        let mut inks: Vec<u32> = self.words.iter().map(|w| w.ink).collect();
        inks.sort_unstable();
        inks.dedup();
        for ink in inks {
            let paths: Vec<_> = self.words.iter().filter(|w| w.ink == ink).flat_map(|word| {
                let base = (word.line as f32 * self.line + self.ascent) * density;
                word.layout.glyphs.iter().filter_map(move |g| word.layout.path(g, density, word.x * density, base))
            }).collect();
            for (i, c) in cover(paths.iter(), (0.0, 0.0), (width, height), 2)?.into_iter().enumerate() {
                if c > 0 {
                    put(i * 4, ink, u32::from(c));
                }
            }
        }
        Some(Picture { pixels, width, height, left: 0, top: 0 })
    }
}
