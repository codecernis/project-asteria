//! The reader screen: frames, focus and the map.

use asteria_core::Tag;

use super::Model;
use crate::key::Key;

pub const CHAPTER_LOST: &str = "Couldn't read that chapter. Check that your library folder is still there.";

/// What a frame changed on screen.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Changed {
    Nothing,
    /// The word, and all that goes with it.
    Word,
    /// Only the countdown on a status window.
    Countdown,
}

/// While reading. A place is lost only if the app's killed, and then under 5 seconds of it, with room for a slow word.
const SAVE_SECONDS: f64 = 4.0;

impl Model {
    /// A frame will be on screen at `shown_at`, and the next one `length` later.
    pub fn frame(&mut self, shown_at: f64, length: f64) -> Changed {
        let Some(reader) = &mut self.reader else { return Changed::Nothing };
        if !reader.tick(shown_at, length) {
            return if reader.token().tag == Tag::Card { Changed::Countdown } else { Changed::Nothing };
        }
        let playing = reader.playing();
        // Reading stopped short of the end: the next chapter couldn't be loaded.
        if !playing && !reader.at_end() && reader.stop().is_none() {
            self.chapter_lost();
        }
        if !playing || shown_at - self.saved_at > SAVE_SECONDS {
            self.save(shown_at);
        }
        self.settle();
        Changed::Word
    }

    /// A chapter file that can't be read, most likely because the folder went away: say so instead of stopping silently.
    pub(super) fn chapter_lost(&mut self) {
        self.problem = Some(CHAPTER_LOST.into());
    }

    /// Saves at once, and leaves every reading place as it was.
    pub fn toggle_minimap(&mut self) {
        self.minimap_visible = !self.minimap_visible;
        self.progress.minimap_hidden = Some(!self.minimap_visible);
        self.write();
    }

    /// A click or drag on the strip: jump there, which pauses, and show it.
    pub fn pick(&mut self, token: usize) {
        if let Some(reader) = &mut self.reader {
            reader.jump(token as isize);
        }
        self.settle();
    }

    pub fn key_up(&mut self, key: Key, now: f64) {
        let Some(reader) = &mut self.reader else { return };
        match key {
            Key::Space => reader.space_up(now),
            Key::WordBack | Key::WordForward => self.save(now),
            Key::Minimap => self.map_up(now),
            _ => {}
        }
        self.settle();
    }

    /// Lost focus pauses reading, ends any hold and saves; nothing resumes by itself.
    pub fn focus_lost(&mut self, now: f64) {
        if self.ignores_focus || self.reader.is_none() {
            return;
        }
        self.map_due = None;
        self.close_zoom(false, now);
        self.pause_and_save(now);
    }

    /// The screen went dark, so nobody's reading.
    pub fn screen_slept(&mut self, now: f64) {
        if self.playing() {
            self.pause_and_save(now);
        }
    }

    fn pause_and_save(&mut self, now: f64) {
        if let Some(reader) = &mut self.reader {
            reader.pause();
        }
        self.settle();
        self.save(now);
    }
}
