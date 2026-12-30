//! The paragraph around the current word, for the paused view.

use std::ops::Range;

use asteria_core::{Chapter, Reader, Tag};

/// Enough to fill the space without overflowing it.
const REACH: usize = 55;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Ink {
    Faint,
    Secondary,
    /// The word being read, with a mark behind it.
    Here,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Run {
    pub text: String,
    pub ink: Ink,
}

pub type Text = Vec<Run>;

/// Fullest first. The paragraph being read is in all of them, so a small window drops its neighbours and not the text
/// you stopped at.
pub fn text(reader: &Reader) -> Vec<Text> {
    let chapter = reader.chapter();
    let mut at = reader.index();
    while at > 0 && chapter.tokens[at].tag == Tag::Pause {
        at -= 1;
    }
    let p = chapter.tokens[at].paragraph;
    let here = chapter.range(p);
    let around = |back: usize, on: usize| here.start.max(at.saturating_sub(back))..here.end.min(at + on);
    let current = words(around(REACH, REACH), &here, chapter, Some(at));
    // A one-line paragraph says little, so show its neighbours too.
    if here.len() >= 25 {
        return vec![current, words(around(12, 25), &here, chapter, Some(at))];
    }
    let gap = || vec![Run { text: "\n\n".into(), ink: Ink::Faint }];
    let before = neighbour(p, -1, chapter).map(|r| [words(r.start.max(r.end.saturating_sub(30))..r.end, &r, chapter, None), gap()].concat());
    let after = neighbour(p, 1, chapter).map(|r| [gap(), words(r.start..r.end.min(r.start + 30), &r, chapter, None)].concat());
    let mut out = vec![current.clone()];
    if let Some(after) = &after {
        out.insert(0, [current.clone(), after.clone()].concat());
    }
    if let Some(before) = &before {
        out.insert(0, [before.clone(), current.clone()].concat());
    }
    if let (Some(before), Some(after)) = (before, after) {
        out.insert(0, [before, current, after].concat());
    }
    out
}

fn neighbour(p: usize, step: isize, chapter: &Chapter) -> Option<Range<usize>> {
    let mut q = p.checked_add_signed(step)?;
    while q < chapter.paragraphs.len() {
        let range = chapter.range(q);
        match chapter.tokens[range.start].tag {
            Tag::Card | Tag::Title => return None,
            Tag::Pause => q = q.checked_add_signed(step)?,
            _ => return Some(range),
        }
    }
    None
}

fn words(shown: Range<usize>, whole: &Range<usize>, chapter: &Chapter, current: Option<usize>) -> Text {
    let mut out: Text = Vec::new();
    let mut add = |text: &str, ink: Ink| match out.last_mut() {
        Some(last) if last.ink == ink => last.text.push_str(text),
        _ => out.push(Run { text: text.into(), ink }),
    };
    let plain = if current.is_none() { Ink::Faint } else { Ink::Secondary };
    if shown.start > whole.start {
        add("… ", Ink::Faint);
    }
    for i in shown.clone() {
        let token = &chapter.tokens[i];
        add(&token.text, if current == Some(i) { Ink::Here } else { plain });
        if !token.glue && i + 1 < shown.end {
            add(" ", plain);
        }
    }
    if shown.end < whole.end {
        add(" …", Ink::Faint);
    }
    out
}
