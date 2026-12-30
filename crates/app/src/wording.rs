//! What the screens say, the same on every system.

use asteria_core::{Reader, Stop};

/// In the order they're shown. The lowest `rank` stays longest where they don't all fit.
pub struct Hint {
    pub keys: &'static str,
    pub does: &'static str,
    pub rank: u8,
}

pub fn hints(can_go_back: bool) -> Vec<Hint> {
    let hint = |keys, does, rank| Hint { keys, does, rank };
    let mut all = vec![
        hint("space", "read", 0), hint("return", "pause", 7), hint("← →", "speed", 2), hint("[ ]", "sentence", 6),
        hint("j k", "word", 9), hint("h l", "chapter", 5), hint("↑ ↓", "size", 8), hint("t", "chapters", 3), hint("m", "map", 4),
    ];
    if can_go_back {
        all.push(hint("b", "back", 1));
    }
    all.push(hint("esc", "library", 1));
    all
}

/// Why it stopped by itself.
pub fn notice(stop: Option<Stop>) -> &'static str {
    match stop {
        Some(Stop::ChapterEnd) => "End of the chapter. Space reads on.",
        Some(Stop::Idle) => "No key for a while, so reading stopped here. b goes back to the last one.",
        None => "",
    }
}

/// Half the speed while Space is held; 325 gives 162.5.
pub fn speed(wpm: i64, slowed: bool) -> String {
    if slowed { format!("{} wpm, half speed", wpm as f64 / 2.0) } else { format!("{wpm} wpm") }
}

/// `Name: value`, when it's short enough to be a stat and not a sentence.
pub fn stat(line: &str) -> Option<(&str, &str)> {
    let (name, value) = line.split_once(':')?;
    let (name, value) = (name.trim(), value.trim());
    (!name.is_empty() && !value.is_empty() && name.chars().count() <= 24).then_some((name, value))
}

/// "New", "Just started" or a percentage.
pub fn progress(fraction: f64) -> String {
    if fraction <= 0.0 {
        "New".into()
    } else if fraction < 0.001 {
        "Just started".into()
    } else if fraction < 0.1 {
        format!("{:.1}%", fraction * 100.0)
    } else {
        format!("{:.0}%", fraction * 100.0)
    }
}

pub fn time_left(seconds: f64) -> String {
    if seconds < 60.0 { "Under a minute left in chapter".into() } else { format!("{:.0} min left in chapter", (seconds / 60.0).round()) }
}

/// Where the reader is in the whole book.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct BookPlace {
    pub chapter: usize,
    pub of: usize,
    pub fraction: f64,
    pub seconds: f64,
}

impl BookPlace {
    pub fn new(reader: &Reader) -> Self {
        BookPlace {
            chapter: reader.chapter_index() + 1, of: reader.book().chapters.len(), fraction: reader.book_fraction(),
            seconds: reader.seconds_left_in_book(),
        }
    }

    fn left(&self) -> String {
        let minutes = self.seconds / 60.0;
        if minutes < 60.0 {
            return format!("{:.0} min left", minutes.round().max(1.0));
        }
        let hours = minutes / 60.0;
        let shown = if hours < 10.0 { format!("{hours:.1}") } else { format!("{:.0}", hours.round()) };
        format!("about {} h left", shown.strip_suffix(".0").unwrap_or(&shown))
    }

    pub fn short(&self) -> String {
        format!("{} of {}  ·  {:.1}%", self.chapter, self.of, self.fraction * 100.0)
    }

    pub fn long(&self) -> String {
        let left = if self.fraction < 1.0 { format!("  ·  {}", self.left()) } else { String::new() };
        format!("Chapter {}{left}", self.short())
    }
}

/// How the covers share a width: as many as fit 24 pt apart, then spread to both margins.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct GridColumns {
    pub count: usize,
    pub gap: f64,
}

impl GridColumns {
    pub const CELL: f64 = 150.0;
    pub const ROW_GAP: f64 = 32.0;
    /// Cover, title, progress. Fixed, so a click's cell is plain arithmetic.
    pub const CELL_HEIGHT: f64 = Self::CELL * 1.5 + 8.0 + 36.0 + 8.0 + 16.0;

    pub fn new(width: f64) -> Self {
        let count = (((width + 24.0) / (Self::CELL + 24.0)) as usize).max(1);
        let gap = if count > 1 { (width - count as f64 * Self::CELL) / (count - 1) as f64 } else { 24.0 };
        GridColumns { count, gap }
    }

    /// The cell under a point, or none between cells.
    pub fn index(&self, x: f64, y: f64, total: usize) -> Option<usize> {
        let (wide, tall) = (Self::CELL + self.gap, Self::CELL_HEIGHT + Self::ROW_GAP);
        if x < 0.0 || y < 0.0 {
            return None;
        }
        let (column, row) = ((x / wide) as usize, (y / tall) as usize);
        let inside = column < self.count && x - column as f64 * wide < Self::CELL && y - row as f64 * tall < Self::CELL_HEIGHT;
        let i = row * self.count + column;
        (inside && i < total).then_some(i)
    }
}
