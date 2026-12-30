//! The reading rules: what's on screen when, where you are in a book, and what's kept on disk.
//! Ported from `player/Sources/PlayerCore`. Nothing here draws, or knows Slint exists.

pub mod chapter_filter;
pub mod library;
pub mod minimap;
pub mod pacing;
pub mod pack;
mod platform;
pub mod position;
pub mod quit_check;
pub mod reader;
pub mod sample;
pub mod settings;
pub mod stable_hash;
pub mod watch;

pub use library::{Access, Library, Opened, Place, Progress};
pub use minimap::{Metrics, MinimapLayout, Rect};
pub use pacing::{Cards, Pacing, Pauses};
pub use pack::{BookInfo, Chapter, ChapterInfo, Paragraph, Tag, Token};
pub use position::Position;
pub use reader::{Reader, Stop};
pub use settings::{ReadingFont, Settings, ThemeName};
pub use watch::WatchState;

/// Letters and digits the way Swift's `Character` counts them: by the first scalar of what a reader sees as one letter.
pub(crate) fn is_word_part(cluster: &str) -> bool {
    cluster.chars().next().is_some_and(char::is_alphanumeric)
}
