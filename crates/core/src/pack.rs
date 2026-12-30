//! Book packs as written by the importer, `src/pack.rs`.

use serde::{Deserialize, Deserializer, de::Error as _};
use std::ops::Range;
use unicode_segmentation::UnicodeSegmentation;

pub const FORMAT_VERSION: i64 = 1;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Tag {
    #[default]
    Normal,
    System,
    Message,
    Title,
    Pause,
    Card,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Token {
    pub text: String,
    pub tag: Tag,
    /// Offset of the anchor letter, in Unicode scalars.
    pub anchor: usize,
    /// Duration as a multiple of one plain word (60 / wpm seconds).
    pub weight: f64,
    pub sentence: i64,
    pub paragraph: usize,
    /// No space before the next token (a split "word—word").
    pub glue: bool,
}

impl Default for Token {
    fn default() -> Self {
        Token { text: String::new(), tag: Tag::Normal, anchor: 0, weight: 1.0, sentence: 0, paragraph: 0, glue: false }
    }
}

impl Token {
    pub fn word(text: &str) -> Token {
        Token { text: text.into(), ..Token::default() }
    }

    /// Drawn word for word the same. Cards have a countdown of their own, and a pause draws nothing.
    pub(crate) fn looks_like(&self, other: &Token) -> bool {
        self.tag != Tag::Card && self.tag != Tag::Pause && self.text == other.text && self.tag == other.tag && self.anchor == other.anchor
    }

    /// The anchor letter's bytes in `text`, with any accents that belong to it. Empty when there's no such letter.
    pub fn anchor_range(&self) -> Range<usize> {
        let Some((at, _)) = self.text.char_indices().nth(self.anchor) else { return 0..0 };
        self.text
            .grapheme_indices(true)
            .map(|(start, g)| start..start + g.len())
            .find(|r| r.contains(&at))
            .unwrap_or(0..0)
    }
}

impl<'de> Deserialize<'de> for Token {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        // A row with a value too many or too few, or a number below zero where that makes no sense, is refused.
        let (text, tag, anchor, weight, sentence, paragraph, glue) = <(String, Tag, usize, f64, i64, usize, i64)>::deserialize(d)?;
        Ok(Token { text, tag, anchor, weight, sentence, paragraph, glue: glue != 0 })
    }
}

#[derive(Clone, Debug, PartialEq, Deserialize)]
pub struct Paragraph {
    pub start: usize,
    pub hash: String,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Chapter {
    pub title: String,
    pub paragraphs: Vec<Paragraph>,
    pub tokens: Vec<Token>,
    /// `weight_after[i]` is the weight of every token after `i`.
    pub weight_after: Vec<f64>,
}

fn check_version<E: serde::de::Error>(version: i64) -> Result<(), E> {
    if version == FORMAT_VERSION { Ok(()) } else { Err(E::custom(format!("pack format {version}; import the book again"))) }
}

impl<'de> Deserialize<'de> for Chapter {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        #[derive(Deserialize)]
        struct Raw {
            format_version: i64,
            title: String,
            paragraphs: Vec<Paragraph>,
            tokens: Vec<Token>,
        }
        let raw = Raw::deserialize(d)?;
        check_version(raw.format_version)?;
        if !add_up(&raw.paragraphs, &raw.tokens) {
            return Err(D::Error::custom("the paragraphs and words don't match"));
        }
        Ok(Chapter::new(raw.title, raw.paragraphs, raw.tokens))
    }
}

/// Every paragraph has at least one word, and they follow each other with no gaps. Everything that looks up a
/// paragraph or a word counts on it. The first one starts at word 0, or the words before it have no paragraph.
fn add_up(paragraphs: &[Paragraph], tokens: &[Token]) -> bool {
    if paragraphs.first().is_none_or(|p| p.start != 0) || paragraphs.len() > tokens.len() {
        return false;
    }
    let mut next = 0;
    for (i, token) in tokens.iter().enumerate() {
        if paragraphs.get(next).is_some_and(|p| p.start == i) {
            next += 1;
        }
        if token.paragraph + 1 != next {
            return false;
        }
    }
    next == paragraphs.len()
}

impl Chapter {
    pub fn new(title: String, paragraphs: Vec<Paragraph>, tokens: Vec<Token>) -> Chapter {
        let mut weight_after = vec![0.0; tokens.len()];
        for i in (0..tokens.len().saturating_sub(1)).rev() {
            weight_after[i] = weight_after[i + 1] + tokens[i + 1].weight;
        }
        Chapter { title, paragraphs, tokens, weight_after }
    }

    /// Token indices of a paragraph, without its closing pause.
    pub fn range(&self, p: usize) -> Range<usize> {
        let end = self.paragraphs.get(p + 1).map_or(self.tokens.len(), |next| next.start);
        let start = self.paragraphs[p].start;
        if end > start + 1 && self.tokens[end - 1].tag == Tag::Pause { start..end - 1 } else { start..end }
    }
}

#[derive(Clone, Debug, PartialEq, Deserialize)]
pub struct ChapterInfo {
    pub title: String,
    pub words: i64,
    pub weight: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct BookInfo {
    pub id: String,
    pub title: String,
    pub author: String,
    pub chapters: Vec<ChapterInfo>,
    /// The EPUB it was imported from ("source_path"), when the importer recorded it.
    pub source: Option<String>,
}

impl<'de> Deserialize<'de> for BookInfo {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        #[derive(Deserialize)]
        struct Raw {
            format_version: i64,
            id: String,
            title: String,
            author: String,
            chapters: Vec<ChapterInfo>,
            source_path: Option<String>,
        }
        let raw = Raw::deserialize(d)?;
        check_version(raw.format_version)?;
        Ok(BookInfo { id: raw.id, title: raw.title, author: raw.author, chapters: raw.chapters, source: raw.source_path })
    }
}

impl BookInfo {
    /// How far through the book a chapter and a fraction of it is, from 0 to 1.
    pub fn fraction(&self, chapter: usize, within: f64) -> f64 {
        let total: f64 = self.chapters.iter().map(|c| c.weight).fold(0.0, |a, b| a + b);
        if total <= 0.0 || chapter >= self.chapters.len() {
            return 0.0;
        }
        let before = self.chapters[..chapter].iter().map(|c| c.weight).fold(0.0, |a, b| a + b);
        ((before + within * self.chapters[chapter].weight) / total).min(1.0)
    }
}
