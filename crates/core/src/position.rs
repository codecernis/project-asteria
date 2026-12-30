//! A reading place that survives the book being imported again after the cleaner changed: indices first, then the
//! paragraph's hash, then its words.

use crate::is_word_part;
use crate::pack::{BookInfo, Chapter};
use serde::Serialize;
use std::collections::HashMap;
use std::rc::Rc;
use unicode_segmentation::UnicodeSegmentation;

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Position {
    pub chapter: i64,
    pub chapter_title: String,
    /// The paragraph's first words, for when its text was edited.
    pub context: Vec<String>,
    pub hash: String,
    pub paragraph: i64,
    /// Tokens into the paragraph.
    pub word: i64,
}

impl Position {
    pub fn new(index: usize, chapter: &Chapter, token: usize) -> Position {
        let p = chapter.tokens[token].paragraph;
        Position {
            chapter: index as i64,
            chapter_title: chapter.title.clone(),
            context: words(chapter, p),
            hash: chapter.paragraphs[p].hash.clone(),
            paragraph: p as i64,
            word: token as i64 - chapter.paragraphs[p].start as i64,
        }
    }

    /// Where this place is now. `load` returns `None` for a chapter that can't be read.
    pub fn resolve(&self, book: &BookInfo, load: &dyn Fn(usize) -> Option<Rc<Chapter>>) -> Option<(usize, usize)> {
        let count = book.chapters.len();
        if count == 0 {
            return None;
        }
        // These come from a file that can be edited by hand: keep the nearest real place.
        let chapter = self.chapter.clamp(0, count as i64 - 1) as usize;
        let paragraph = self.paragraph.clamp(0, i64::from(i32::MAX)) as usize;
        // Chapters worth searching: the same title (nearest first), then the neighbours.
        let mut order: Vec<usize> = (0..count).filter(|&i| book.chapters[i].title == self.chapter_title).collect();
        order.sort_by_key(|i| i.abs_diff(chapter));
        for step in [0, -1, 1, -2, 2, -3, 3] {
            if let Some(near) = chapter.checked_add_signed(step).filter(|&i| i < count && !order.contains(&i)) {
                order.push(near);
            }
        }
        let mut loaded: HashMap<usize, Rc<Chapter>> = HashMap::new();
        for &index in order.iter().take(10) {
            let Some(c) = load(index) else { continue };
            loaded.insert(index, c.clone());
            if !self.can_match(&c) {
                continue;
            }
            let same = (0..c.paragraphs.len()).filter(|&p| c.paragraphs[p].hash == self.hash);
            if let Some(p) = same.min_by_key(|p| p.abs_diff(paragraph)) {
                return Some((index, self.token(&c, p)));
            }
        }
        let mut best: Option<(f64, usize, usize, usize)> = None;
        for &index in &order {
            let Some(c) = loaded.get(&index).filter(|c| self.can_match(c)) else { continue };
            for p in 0..c.paragraphs.len() {
                let score = self.similarity(&words(c, p));
                if score < 0.5 {
                    continue;
                }
                let distance = index.abs_diff(chapter) * 10_000 + p.abs_diff(paragraph);
                if best.is_none_or(|b| score > b.0 || (score == b.0 && distance < b.1)) {
                    best = Some((score, distance, index, p));
                }
            }
        }
        if let Some((_, _, index, p)) = best {
            return Some((index, self.token(&loaded[&index], p)));
        }
        // Nothing matches: the nearest place that exists.
        let index = order.iter().copied().find(|i| loaded.contains_key(i)).unwrap_or(chapter);
        let c = loaded.get(&index).cloned().or_else(|| load(index))?;
        Some((index, self.token(&c, paragraph.min(c.paragraphs.len() - 1))))
    }

    /// A short line such as “Yes.” proves nothing in another chapter.
    fn can_match(&self, c: &Chapter) -> bool {
        self.context.len() >= 4 || c.title == self.chapter_title
    }

    fn token(&self, c: &Chapter, p: usize) -> usize {
        let range = c.range(p);
        range.start + self.word.clamp(0, range.len() as i64 - 1) as usize
    }

    /// Shared words over all words, 0 to 1.
    fn similarity(&self, other: &[String]) -> f64 {
        if self.context.is_empty() || other.is_empty() {
            return 0.0;
        }
        let mut bag: HashMap<&str, usize> = HashMap::new();
        for w in &self.context {
            *bag.entry(w).or_default() += 1;
        }
        let mut shared = 0;
        for w in other {
            if let Some(n) = bag.get_mut(w.as_str()).filter(|n| **n > 0) {
                *n -= 1;
                shared += 1;
            }
        }
        2.0 * f64::from(shared) / (self.context.len() + other.len()) as f64
    }
}

/// The first words of a paragraph, small and without punctuation. Letter by letter, as Swift lowers them: a final
/// sigma isn't special, or a place saved by one app wouldn't match in the other.
fn words(chapter: &Chapter, p: usize) -> Vec<String> {
    let mut found = Vec::new();
    for token in chapter.tokens[chapter.range(p)].iter().take(40) {
        let low: String = token.text.chars().flat_map(char::to_lowercase).collect();
        let mut word = String::new();
        for cluster in low.graphemes(true) {
            if is_word_part(cluster) {
                word.push_str(cluster);
            } else if !word.is_empty() {
                found.push(std::mem::take(&mut word));
            }
        }
        if !word.is_empty() {
            found.push(word);
        }
    }
    found
}
