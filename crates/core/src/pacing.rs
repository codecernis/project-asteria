//! The reader's own taste in timing, laid over the times the importer wrote.

use crate::pack::{Chapter, Tag, Token};
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Pauses {
    Short,
    #[default]
    Normal,
    Long,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Cards {
    Shorter,
    #[default]
    Normal,
    Longer,
    Wait,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Pacing {
    pub pauses: Pauses,
    pub cards: Cards,
}

impl Pauses {
    pub const ALL: [Pauses; 3] = [Pauses::Short, Pauses::Normal, Pauses::Long];

    /// How much of the importer's rest to keep: a full stop is 2.2 plain words as written, so 1.6, 2.2 or 2.8.
    fn share(self) -> f64 {
        match self {
            Pauses::Short => 0.5,
            Pauses::Normal => 1.0,
            Pauses::Long => 1.5,
        }
    }
}

impl Cards {
    pub const ALL: [Cards; 4] = [Cards::Shorter, Cards::Normal, Cards::Longer, Cards::Wait];

    fn share(self) -> f64 {
        match self {
            Cards::Shorter => 0.7,
            Cards::Longer => 1.5,
            Cards::Normal | Cards::Wait => 1.0,
        }
    }
}

/// The importer gives a scene break 2 words: 0.3 s at 400 wpm, over before you see it.
const SCENE_BREAK_WRITTEN: f64 = 2.0;
const SCENE_BREAK_SHOWN: f64 = 5.0;

impl Pacing {
    /// The weight a token should have. The importer multiplies a word's length by its rest, so the rest comes
    /// back out by dividing. That holds for 8.3 million words of real books; the few it doesn't are left alone.
    pub fn weight(&self, token: &Token) -> f64 {
        match token.tag {
            Tag::Card => token.weight * self.cards.share(),
            Tag::Pause if token.weight == SCENE_BREAK_WRITTEN => SCENE_BREAK_SHOWN,
            Tag::Pause | Tag::Title => token.weight,
            Tag::Normal | Tag::System | Tag::Message => {
                if self.pauses == Pauses::Normal || token.weight <= 1.0 {
                    return token.weight;
                }
                let length = length_factor(&token.text);
                let rest = token.weight / length;
                if rest > 1.001 { length * (1.0 + (rest - 1.0) * self.pauses.share()) } else { token.weight }
            }
        }
    }
}

/// `length_factor` and `letters` in the importer's src/token.rs.
pub fn length_factor(text: &str) -> f64 {
    let letters = text.chars().filter(|c| c.is_alphanumeric()).count();
    (1.0 + 0.1 * letters.saturating_sub(5) as f64).min(1.8)
}

impl Chapter {
    /// The same words in the same places, with the reader's timing.
    pub fn paced(&self, pacing: Pacing) -> Chapter {
        let tokens = self.tokens.iter().map(|t| Token { weight: pacing.weight(t), ..t.clone() }).collect();
        Chapter::new(self.title.clone(), self.paragraphs.clone(), tokens)
    }
}
