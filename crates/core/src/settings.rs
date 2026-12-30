//! `settings.json` in the home folder. A missing key takes its default, an unknown one is ignored, so a file from an
//! older or newer version still loads.

use crate::pacing::{Cards, Pauses};
use crate::watch::Listing;
use serde::de::{DeserializeOwned, Error as _};
use serde::{Deserialize, Deserializer, Serialize};
use serde_json::{Map, Value};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum ThemeName {
    #[default]
    Mocha,
    Night,
    Everforest,
    Paper,
}

impl ThemeName {
    pub const ALL: [ThemeName; 4] = [ThemeName::Mocha, ThemeName::Night, ThemeName::Everforest, ThemeName::Paper];
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum ReadingFont {
    #[default]
    Serif,
    Sans,
    Rounded,
}

impl ReadingFont {
    pub const ALL: [ReadingFont; 3] = [ReadingFont::Serif, ReadingFont::Sans, ReadingFont::Rounded];
}

pub const SMALLEST_TEXT: f64 = 0.6;
pub const LARGEST_TEXT: f64 = 1.6;
pub const TEXT_STEP: f64 = 0.1;

/// Fields are in the order of their names, as the Swift app writes them.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Settings {
    pub cards: Cards,
    /// `None` until the reader sets one.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub default_wpm: Option<i64>,
    pub font: ReadingFont,
    /// The lines and ticks around the word.
    pub guides: bool,
    /// Stop at a chapter's end after this long with no key or click. 0 is never.
    pub idle_minutes: i64,
    /// The list of keys, while paused.
    pub key_hints: bool,
    /// How long to rest at commas and full stops.
    pub pauses: Pauses,
    pub ramp_up: bool,
    /// File name to "size-mtime", for files already handled in the watched folder.
    pub seen: Listing,
    /// Stop before the next chapter instead of reading on.
    pub stops_at_chapter_end: bool,
    /// Change it with `set_text_scale`, which keeps it in range.
    pub text_scale: f64,
    pub theme: ThemeName,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub watch_folder: Option<String>,
    pub watching: bool,
    /// Hide everything but the word while reading, not just dim it.
    pub word_only: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            cards: Cards::Normal,
            default_wpm: None,
            font: ReadingFont::Serif,
            guides: true,
            idle_minutes: 20,
            key_hints: true,
            pauses: Pauses::Normal,
            ramp_up: true,
            seen: Listing::new(),
            stops_at_chapter_end: false,
            text_scale: 1.0,
            theme: ThemeName::Mocha,
            watch_folder: None,
            watching: false,
            word_only: false,
        }
    }
}

impl Settings {
    pub fn set_text_scale(&mut self, scale: f64) {
        self.text_scale = scale.clamp(SMALLEST_TEXT, LARGEST_TEXT);
    }
}

impl<'de> Deserialize<'de> for Settings {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let map = Map::<String, Value>::deserialize(d)?;
        /// Absent or null is `None`; anything else has to fit.
        fn strict<T: DeserializeOwned, E: serde::de::Error>(map: &Map<String, Value>, key: &str) -> Result<Option<T>, E> {
            map.get(key).map_or(Ok(None), |v| serde_json::from_value(v.clone()).map_err(E::custom))
        }
        /// A choice this version doesn't know, from a newer one or a slip by hand, takes its default. Failing here
        /// would call the whole file damaged and forget the watched folder with it.
        fn choice<T: DeserializeOwned>(map: &Map<String, Value>, key: &str, fallback: T) -> T {
            map.get(key).and_then(|v| serde_json::from_value(v.clone()).ok()).unwrap_or(fallback)
        }
        let mut s = Settings { default_wpm: strict::<_, D::Error>(&map, "defaultWpm")?, ..Settings::default() };
        s.ramp_up = strict::<_, D::Error>(&map, "rampUp")?.unwrap_or(true);
        s.set_text_scale(strict::<_, D::Error>(&map, "textScale")?.unwrap_or(1.0));
        s.watch_folder = strict::<_, D::Error>(&map, "watchFolder")?;
        s.watching = strict::<_, D::Error>(&map, "watching")?.unwrap_or(false);
        s.seen = strict::<_, D::Error>(&map, "seen")?.unwrap_or_default();
        s.pauses = choice(&map, "pauses", s.pauses);
        s.cards = choice(&map, "cards", s.cards);
        s.stops_at_chapter_end = choice(&map, "stopsAtChapterEnd", s.stops_at_chapter_end);
        s.idle_minutes = choice(&map, "idleMinutes", s.idle_minutes).clamp(0, 24 * 60);
        s.theme = choice(&map, "theme", s.theme);
        s.font = choice(&map, "font", s.font);
        s.guides = choice(&map, "guides", s.guides);
        s.key_hints = choice(&map, "keyHints", s.key_hints);
        s.word_only = choice(&map, "wordOnly", s.word_only);
        if s.text_scale.is_nan() {
            return Err(D::Error::custom("textScale"));
        }
        Ok(s)
    }
}
