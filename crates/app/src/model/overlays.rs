//! Reader keys, and the two things that open over the reader: the zoom and the chapter list.

use asteria_core::settings::TEXT_STEP;
use asteria_core::{chapter_filter, reader};

use super::{ChapterList, Effect, Model, Zoom};
use crate::key::Key;

/// How long the speed stays bright: dimmed, the change was hard to see.
const SPEED_SECONDS: f64 = 0.9;

impl Model {
    pub(super) fn reader_key(&mut self, key: Key, repeat: bool, now: f64) -> bool {
        if self.chapter_list.is_some() {
            return self.chapter_list_key(key, repeat, now);
        }
        if self.zoom.is_some() {
            // Only `m`, held, and Esc mean anything with the zoom open.
            if key == Key::Escape && !repeat {
                self.close_zoom(false, now);
            }
            return true;
        }
        let Some(reader) = &mut self.reader else { return false };
        match key {
            Key::Space if !repeat => reader.space_down(now),
            Key::Left | Key::Right => {
                reader.change_speed(if key == Key::Right { reader::STEP } else { -reader::STEP }, now);
                self.speed_until = Some(now + SPEED_SECONDS);
            }
            Key::Up => self.change_text(TEXT_STEP),
            Key::Down => self.change_text(-TEXT_STEP),
            Key::Rewind => reader.rewind(now),
            Key::Skip => reader.skip(now),
            Key::PreviousChapter | Key::NextChapter => {
                let (from, by) = (reader.chapter_index(), if key == Key::NextChapter { 1 } else { -1 });
                reader.jump_chapter(by, now);
                // A chapter that exists but didn't open can't be read.
                if reader.chapter_index() == from && from.checked_add_signed(by).is_some_and(|to| to < reader.book().chapters.len()) {
                    self.chapter_lost();
                }
            }
            Key::WordBack => reader.step(-1),
            Key::WordForward => reader.step(1),
            Key::Back if !repeat => reader.go_back(),
            // Space skips a status window; this pauses on one.
            Key::Enter if !repeat => if reader.playing() { reader.pause() } else { reader.play(now) },
            Key::Chapters | Key::Minimap | Key::Escape => {
                // A held Esc must not go on to close the book after closing an overlay.
                match key {
                    _ if repeat => {}
                    Key::Chapters => self.open_chapter_list(),
                    Key::Minimap => self.map_down(now),
                    _ => self.close(),
                }
                return true;
            }
            _ => {}
        }
        // A held j or k would write the file on every repeat; letting go saves instead.
        if !self.playing() && !repeat {
            self.save(now);
        }
        true
    }

    /// Rounded, so ten steps up from 0.6 land on 1.6 and not 1.5999999.
    pub fn change_text(&mut self, step: f64) {
        self.change(|s| s.set_text_scale(((s.text_scale + step) * 10.0).round() / 10.0));
    }

    // m: tap or hold

    fn map_down(&mut self, now: f64) {
        self.map_due.get_or_insert(now + reader::HOLD_SECONDS);
    }

    /// Up before it was due is a tap; after it, the end of a hold.
    pub(super) fn map_up(&mut self, now: f64) {
        if self.map_due.take().is_some() { self.toggle_minimap() } else { self.close_zoom(true, now) }
    }

    pub(super) fn open_zoom(&mut self) {
        if self.zoom.is_some() || self.chapter_list.is_some() {
            return;
        }
        let Some(reader) = &mut self.reader else { return };
        self.zoom = Some(Zoom { resumes: reader.playing(), clicked: false });
        reader.pause();
    }

    /// Resuming is for a released key; Esc and lost focus leave it paused. A click in the zoom has moved the place, so
    /// that stays paused too.
    pub fn close_zoom(&mut self, resume: bool, now: f64) {
        let Some(zoom) = self.zoom.take() else { return };
        if resume && zoom.resumes && !zoom.clicked && let Some(reader) = &mut self.reader {
            reader.play(now);
        }
        self.settle();
        self.save(now);
    }

    /// A click on a word: go there and stay paused.
    pub fn zoom_pick(&mut self, token: usize, now: f64) {
        let (Some(reader), Some(zoom)) = (&mut self.reader, &mut self.zoom) else { return };
        reader.jump(token as isize);
        zoom.clicked = true;
        self.save(now);
    }

    // Chapter list

    fn open_chapter_list(&mut self) {
        let Some(reader) = &mut self.reader else { return };
        reader.pause();
        self.chapter_list =
            Some(ChapterList { query: String::new(), matches: (0..reader.book().chapters.len()).collect(), selected: reader.chapter_index() });
    }

    pub fn close_chapter_list(&mut self) {
        if self.chapter_list.take().is_some() {
            // Now, not when the search box is taken down: a key pressed before that would go into it.
            self.effects.push(Effect::LeaveSearch);
        }
    }

    pub fn search_chapters(&mut self, query: &str) {
        let (Some(reader), Some(list)) = (&self.reader, &mut self.chapter_list) else { return };
        // The field reports its own opening; that must not undo the picked row.
        if query == list.query {
            return;
        }
        let titles: Vec<&str> = reader.book().chapters.iter().map(|c| c.title.as_str()).collect();
        *list = ChapterList { query: query.into(), matches: chapter_filter::matches(query, &titles), selected: 0 };
    }

    /// Goes to the chapter's first word and stays paused.
    pub fn choose_chapter(&mut self, row: usize, now: f64) {
        let Some(&chapter) = self.chapter_list.as_ref().and_then(|list| list.matches.get(row)) else { return };
        self.close_chapter_list();
        let Some(reader) = &mut self.reader else { return };
        // Already in it: that's no reason to lose the word.
        if chapter == reader.chapter_index() {
            return;
        }
        reader.go_to_chapter(chapter);
        if reader.chapter_index() != chapter {
            self.chapter_lost();
        }
        self.save(now);
    }

    /// Letters and the cursor keys belong to the search field; only these are the list's.
    fn chapter_list_key(&mut self, key: Key, repeat: bool, now: f64) -> bool {
        let Some(list) = &mut self.chapter_list else { return false };
        match key {
            Key::Up => list.selected = list.selected.saturating_sub(1),
            Key::Down => list.selected = (list.selected + 1).min(list.matches.len().saturating_sub(1)),
            Key::Enter => {
                let row = list.selected;
                self.choose_chapter(row, now);
            }
            Key::Escape => self.close_chapter_list(),
            // The t that opened the list, still held: not the start of a search.
            Key::Chapters if repeat && list.query.is_empty() => {}
            _ => return false,
        }
        true
    }

    /// The book is going away, or another is opening.
    pub(super) fn end_overlays(&mut self) {
        self.map_due = None;
        self.zoom = None;
        self.close_chapter_list();
    }
}
