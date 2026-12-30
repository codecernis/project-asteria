//! The reading engine. It never looks at a clock: every call is given the time, so the app drives it from the
//! screen's frames and tests from a loop.
//!
//! Each word's deadline is the last deadline plus its own duration, so a late frame never pushes later words back
//! and errors can't add up.

use crate::pacing::{Cards, Pacing};
use crate::pack::{BookInfo, Chapter, Tag, Token};
use crate::position::Position;
use std::rc::Rc;

pub const SLOWEST: i64 = 100;
pub const FASTEST: i64 = 1000;
pub const STEP: i64 = 25;
/// After a pause, words start 60% slower and ease to full speed.
pub const RAMP_SECONDS: f64 = 2.0;
pub const RAMP_EXTRA: f64 = 0.6;
/// Later than this means the computer slept or stalled: carry on from here instead of racing to catch up.
pub const STALL_SECONDS: f64 = 0.25;
/// A key press shorter than this is a tap, longer is a hold.
pub const HOLD_SECONDS: f64 = 0.25;
/// A word that looks like the one before it starts with a blink this long, or it would seem stuck.
pub const BLINK_SECONDS: f64 = 0.05;
/// After a longer break than this, reading starts the sentence again.
pub const BREAK_SECONDS: f64 = 5.0;
/// This many words after a jump, it's where you're reading.
const SETTLE_WORDS: u32 = 20;

/// Why reading stopped by itself at the start of a chapter.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stop {
    ChapterEnd,
    Idle,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Spot {
    chapter: usize,
    index: usize,
}

/// Space is down on a card, which waits.
struct Hold {
    since: f64,
    remaining: f64,
}

pub struct Reader {
    book: BookInfo,
    load: Box<dyn Fn(usize) -> Option<Rc<Chapter>>>,
    chapter_index: usize,
    /// The chapter as imported; `chapter` is this with the reader's own timing.
    written: Rc<Chapter>,
    chapter: Rc<Chapter>,
    index: usize,
    wpm: i64,
    playing: bool,
    /// When the current token is due to be replaced.
    deadline: f64,
    shown_at: f64,
    ramp_start: f64,
    hold: Option<Hold>,
    /// Space went down on a word: half speed until it comes up.
    slow_since: Option<f64>,
    /// This word looks just like the one it replaced.
    repeated: bool,
    /// The last time seen while playing.
    seen_at: f64,
    /// When reading stopped, if the place hasn't been moved by hand since.
    stopped_at: Option<f64>,
    /// Off: words start at full speed after a pause.
    pub ramp_enabled: bool,
    stop: Option<Stop>,
    /// Stop before the next chapter instead of reading on.
    pub stops_at_chapter_end: bool,
    /// Stop there anyway when nobody has touched anything for this long.
    pub idle_seconds: Option<f64>,
    /// The last key or click, and the word on screen then.
    touch: (f64, Spot),
    /// Where reading was before the last jump away from it.
    back: Option<Spot>,
    /// This is a place that's been read, not one only passed through on the way to somewhere else.
    settled: bool,
    words_since_jump: u32,
    pacing: Pacing,
}

impl Reader {
    /// `None` when the chapter to start in can't be read.
    pub fn new(book: BookInfo, at: Option<&Position>, wpm: i64, load: impl Fn(usize) -> Option<Rc<Chapter>> + 'static) -> Option<Reader> {
        let (chapter_index, index) = at.and_then(|p| p.resolve(&book, &load)).unwrap_or((0, 0));
        let written = load(chapter_index)?;
        Some(Reader {
            book,
            load: Box::new(load),
            chapter_index,
            chapter: Rc::new(written.paced(Pacing::default())),
            written,
            index,
            wpm: wpm.clamp(SLOWEST, FASTEST),
            playing: false,
            deadline: 0.0,
            shown_at: 0.0,
            ramp_start: 0.0,
            hold: None,
            slow_since: None,
            repeated: false,
            seen_at: 0.0,
            // Opened again at a saved place: that's a break too.
            stopped_at: at.map(|_| f64::NEG_INFINITY),
            ramp_enabled: true,
            stop: None,
            stops_at_chapter_end: false,
            idle_seconds: None,
            touch: (0.0, Spot { chapter: 0, index: 0 }),
            back: None,
            settled: true,
            words_since_jump: 0,
            pacing: Pacing::default(),
        })
    }

    pub fn book(&self) -> &BookInfo {
        &self.book
    }
    pub fn chapter_index(&self) -> usize {
        self.chapter_index
    }
    pub fn chapter(&self) -> &Rc<Chapter> {
        &self.chapter
    }
    pub fn index(&self) -> usize {
        self.index
    }
    pub fn wpm(&self) -> i64 {
        self.wpm
    }
    pub fn playing(&self) -> bool {
        self.playing
    }
    pub fn deadline(&self) -> f64 {
        self.deadline
    }
    /// Set until reading goes on or the place moves.
    pub fn stop(&self) -> Option<Stop> {
        self.stop
    }
    pub fn pacing(&self) -> Pacing {
        self.pacing
    }
    /// Takes effect from the next word.
    pub fn set_pacing(&mut self, pacing: Pacing) {
        if pacing != self.pacing {
            self.pacing = pacing;
            self.chapter = Rc::new(self.written.paced(pacing));
        }
    }

    pub fn token(&self) -> &Token {
        &self.chapter.tokens[self.index]
    }
    pub fn position(&self) -> Position {
        Position::new(self.chapter_index, &self.chapter, self.index)
    }
    pub fn holding(&self) -> bool {
        self.hold.is_some()
    }
    pub fn slowed(&self) -> bool {
        self.slow_since.is_some()
    }
    pub fn at_end(&self) -> bool {
        self.chapter_index + 1 == self.book.chapters.len() && self.index + 1 == self.chapter.tokens.len()
    }

    pub fn chapter_fraction(&self) -> f64 {
        let whole = self.chapter.weight_after[0] + self.chapter.tokens[0].weight;
        1.0 - self.chapter.weight_after[self.index] / whole
    }
    pub fn book_fraction(&self) -> f64 {
        if self.at_end() { 1.0 } else { self.book.fraction(self.chapter_index, self.chapter_fraction()) }
    }
    pub fn seconds_left_in_chapter(&self) -> f64 {
        (self.chapter.weight_after[self.index] + self.token().weight) * 60.0 / self.wpm as f64
    }
    /// As the chapters to come were imported: at another pacing it's a little off, like any guess at time.
    pub fn seconds_left_in_book(&self) -> f64 {
        let to_come: f64 = self.book.chapters.iter().skip(self.chapter_index + 1).map(|c| c.weight).fold(0.0, |a, b| a + b);
        self.seconds_left_in_chapter() + to_come * 60.0 / self.wpm as f64
    }

    /// A status window that stays until Space.
    pub fn waiting(&self) -> bool {
        self.pacing.cards == Cards::Wait && self.token().tag == Tag::Card
    }

    pub fn ramp(&self, time: f64) -> f64 {
        if !self.ramp_enabled {
            return 1.0;
        }
        let p = ((time - self.ramp_start) / RAMP_SECONDS).clamp(0.0, 1.0);
        1.0 + RAMP_EXTRA * (1.0 - p) * (1.0 - p)
    }

    fn plain_seconds(&self) -> f64 {
        self.token().weight * 60.0 / self.wpm as f64
    }

    /// How long the current token stays up if it appears at `time`.
    fn duration(&self, time: f64) -> f64 {
        let base = self.plain_seconds() * if self.slowed() { 2.0 } else { 1.0 };
        if self.token().tag == Tag::Card { base } else { base * self.ramp(time) }
    }

    /// How much of a card's time is left, 1 to 0, and in seconds.
    pub fn card_remaining(&self, time: f64) -> (f64, f64) {
        if self.waiting() {
            return (1.0, 0.0);
        }
        if !self.playing {
            return (1.0, self.plain_seconds());
        }
        let total = (self.deadline - self.shown_at).max(0.001);
        let left = self.hold.as_ref().map_or(self.deadline - time, |h| h.remaining).max(0.0).min(total);
        (left / total, left)
    }

    /// Move on if the current token's time is up. `frame` is the display's frame length: a word changes on the frame
    /// nearest its deadline. Returns true when the token changed or reading stopped.
    pub fn tick(&mut self, now: f64, frame: f64) -> bool {
        if !self.playing {
            return false;
        }
        self.seen_at = now;
        if self.hold.is_some() || self.waiting() {
            return false;
        }
        self.turn(now, frame)
    }

    fn turn(&mut self, now: f64, frame: f64) -> bool {
        // Kept so the word can be compared even when the next one is in another chapter.
        let (chapter, at) = (self.chapter.clone(), self.index);
        if now - self.deadline > STALL_SECONDS {
            self.deadline = now;
        }
        let mut changed = false;
        while self.playing && now + frame / 2.0 >= self.deadline {
            let due = self.deadline;
            changed = true;
            let from = self.token().tag;
            if !self.advance(due) {
                self.pause();
                break;
            }
            // Your eyes are still on the window, not where the words come.
            if from == Tag::Card && self.token().tag != Tag::Card {
                self.ramp_start = due;
            }
            self.show(due);
            if self.waiting() {
                break;
            }
        }
        if changed {
            self.repeated = self.token().looks_like(&chapter.tokens[at]);
        }
        changed
    }

    fn show(&mut self, time: f64) {
        self.shown_at = time;
        self.deadline = time + self.duration(time);
    }

    /// Whether to leave the word out for now: it's about to look the same as the last one.
    pub fn blank(&self, now: f64) -> bool {
        self.playing && self.repeated && now - self.shown_at < BLINK_SECONDS.min((self.deadline - self.shown_at) / 3.0)
    }

    fn restart(&mut self, now: f64) {
        self.hold = None;
        self.repeated = false;
        self.ramp_start = now;
        self.show(now);
    }

    /// False when reading can't go on: the end of the book, a chapter that can't be read, or a `stop`.
    fn advance(&mut self, time: f64) -> bool {
        self.words_since_jump = self.words_since_jump.saturating_add(1);
        if self.words_since_jump > SETTLE_WORDS {
            self.settled = true;
        }
        if self.index + 1 < self.chapter.tokens.len() {
            self.index += 1;
            return true;
        }
        if !self.open(self.chapter_index.checked_add(1)) {
            return false;
        }
        if self.idle_seconds.is_some_and(|idle| time - self.touch.0 > idle) {
            self.stop = Some(Stop::Idle);
            self.back = Some(self.touch.1);
        } else if self.stops_at_chapter_end {
            self.stop = Some(Stop::ChapterEnd);
        }
        self.stop.is_none()
    }

    fn spot(&self) -> Spot {
        Spot { chapter: self.chapter_index, index: self.index }
    }

    /// Someone's there: a key or a click.
    pub fn touched(&mut self, now: f64) {
        self.touch = (now, self.spot());
    }

    /// Runs something that moves the place, and remembers where reading was. A row of jumps keeps the first one's start.
    fn jumping(&mut self, go: impl FnOnce(&mut Reader)) {
        let from = self.spot();
        go(self);
        let to = self.spot();
        if from == to {
            return;
        }
        // Whoever jumped is here now.
        self.touch.1 = to;
        self.stop = None;
        self.stopped_at = None;
        if self.settled {
            self.back = Some(from);
        }
        self.settled = false;
        self.words_since_jump = 0;
    }

    pub fn can_go_back(&self) -> bool {
        self.back.is_some_and(|b| b != self.spot())
    }

    /// To the word you were reading before the last jump, paused. Again, and you're where you jumped to.
    pub fn go_back(&mut self) {
        let from = self.spot();
        let Some(target) = self.back.filter(|b| *b != from) else { return };
        if target.chapter != self.chapter_index && !self.open(Some(target.chapter)) {
            return;
        }
        self.pause();
        self.index = target.index.min(self.chapter.tokens.len() - 1);
        self.back = Some(from);
        self.settled = true;
        self.stop = None;
        // You've been away from it, so it starts the sentence again.
        self.stopped_at = Some(f64::NEG_INFINITY);
    }

    /// The first word of another chapter. False, and nothing moves, when it isn't there or can't be read.
    fn open(&mut self, target: Option<usize>) -> bool {
        let Some(target) = target.filter(|t| *t < self.book.chapters.len()) else { return false };
        let Some(next) = (self.load)(target) else { return false };
        self.chapter = Rc::new(next.paced(self.pacing));
        self.written = next;
        self.chapter_index = target;
        self.index = 0;
        true
    }

    pub fn play(&mut self, now: f64) {
        if self.playing || self.at_end() {
            return;
        }
        if self.stopped_at.is_some_and(|at| now - at > BREAK_SECONDS)
            && let Some(start) = self.start(self.token().sentence).filter(|s| *s < self.index)
        {
            self.index = start;
        }
        self.stopped_at = None;
        self.stop = None;
        self.settled = true;
        self.touched(now);
        self.seen_at = now;
        self.playing = true;
        self.restart(now);
    }

    pub fn pause(&mut self) {
        if self.playing {
            self.stopped_at = Some(self.seen_at);
        }
        self.playing = false;
        self.hold = None;
        self.slow_since = None;
    }

    /// Space went down. Paused, it plays at once. On a running card it starts a hold. On words it halves the speed at
    /// once; if it turns out to be a tap, `space_up` pauses.
    pub fn space_down(&mut self, now: f64) {
        if !self.playing {
            return self.play(now);
        }
        if self.hold.is_some() || self.slow_since.is_some() {
            return;
        }
        if self.token().tag == Tag::Card {
            self.hold = Some(Hold { since: now, remaining: (self.deadline - now).max(0.0) });
        } else {
            self.slow_since = Some(now);
            self.rescale(2.0, now);
        }
    }

    /// Space came up. A tap pauses, or skips the card; a hold lets the words go back to full speed, or the card's
    /// countdown go on.
    pub fn space_up(&mut self, now: f64) {
        if let Some(since) = self.slow_since {
            if now - since < HOLD_SECONDS {
                return self.pause();
            }
            self.slow_since = None;
            return self.rescale(0.5, now);
        }
        let Some(held) = self.hold.take() else { return };
        if now - held.since < HOLD_SECONDS {
            self.deadline = now;
            self.turn(now, 0.0);
        } else {
            // Never snatch the card away the moment the key is released.
            self.deadline = now + held.remaining.max(0.5);
        }
    }

    pub fn change_speed(&mut self, delta: i64, now: f64) {
        let old = self.wpm;
        self.wpm = (self.wpm + delta).clamp(SLOWEST, FASTEST);
        self.rescale(old as f64 / self.wpm as f64, now);
    }

    /// The word on screen keeps its share of time at the new speed.
    fn rescale(&mut self, ratio: f64, now: f64) {
        if let Some(hold) = &mut self.hold {
            hold.remaining *= ratio;
        }
        if self.playing {
            self.deadline = now + (self.deadline - now).max(0.0) * ratio;
            self.shown_at = now - (now - self.shown_at) * ratio;
        }
    }

    /// Back to the start of this sentence, or of the one before when already within its first few words.
    pub fn rewind(&mut self, now: f64) {
        self.stopped_at = None;
        self.stop = None;
        let sentence = self.token().sentence;
        let before = |c: &Chapter| {
            let last = c.tokens.iter().filter(|t| t.tag != Tag::Pause && (0..sentence).contains(&t.sentence)).map(|t| t.sentence).max()?;
            start_of(last, c)
        };
        if let Some(start) = self.start(sentence).filter(|s| self.index > s + 2) {
            self.index = start;
        } else if let Some(start) = before(&self.chapter) {
            self.index = start;
        } else if self.open(self.chapter_index.checked_sub(1)) {
            self.index = last_sentence(&self.chapter);
        } else {
            self.index = 0;
        }
        if self.playing {
            self.restart(now);
        }
    }

    /// On to the start of the next sentence, into the next chapter if need be.
    pub fn skip(&mut self, now: f64) {
        self.stopped_at = None;
        self.stop = None;
        let here = self.token().sentence;
        let next = self.chapter.tokens[self.index..].iter().position(|t| t.sentence > here && t.tag != Tag::Pause);
        if let Some(ahead) = next {
            self.index += ahead;
        } else if !self.open(self.chapter_index.checked_add(1)) {
            return;
        }
        if self.playing {
            self.restart(now);
        }
    }

    /// Step one token without any timing, for self-tests.
    pub fn skip_for_test(&mut self) {
        self.advance(self.touch.0);
    }

    fn start(&self, sentence: i64) -> Option<usize> {
        start_of(sentence, &self.chapter)
    }

    /// One visible step in this chapter, never into another. Blank pauses are skipped so one press is always one
    /// change on screen.
    pub fn step(&mut self, delta: isize) {
        self.pause();
        self.stopped_at = None;
        self.stop = None;
        let mut at = self.index.checked_add_signed(delta);
        while let Some(token) = at.and_then(|i| self.chapter.tokens.get(i)) {
            if token.tag != Tag::Pause {
                self.index = at.unwrap_or(self.index);
                return;
            }
            at = at.and_then(|i| i.checked_add_signed(delta));
        }
    }

    /// Land on `target` in this chapter, clamped and off any blank pause.
    pub fn jump(&mut self, target: isize) {
        self.pause();
        self.stopped_at = None;
        let tokens = &self.chapter.tokens;
        let target = target.clamp(0, tokens.len() as isize - 1) as usize;
        let at = (0..=target)
            .rfind(|&i| tokens[i].tag != Tag::Pause)
            .or_else(|| tokens.iter().position(|t| t.tag != Tag::Pause))
            .unwrap_or(0);
        self.jumping(|r| r.index = at);
    }

    /// The first word of any chapter, paused. Does nothing if it can't be read.
    pub fn go_to_chapter(&mut self, target: usize) {
        self.pause();
        self.stopped_at = None;
        self.jumping(|r| {
            r.open(Some(target));
        });
    }

    pub fn jump_chapter(&mut self, delta: isize, now: f64) {
        self.stopped_at = None;
        self.jumping(|r| {
            if !r.open(r.chapter_index.checked_add_signed(delta)) && delta < 0 {
                r.index = 0;
            }
        });
        if self.playing {
            self.restart(now);
        }
    }
}

fn start_of(sentence: i64, chapter: &Chapter) -> Option<usize> {
    chapter.tokens.iter().position(|t| t.sentence == sentence && t.tag != Tag::Pause)
}

fn last_sentence(chapter: &Chapter) -> usize {
    chapter.tokens.iter().rfind(|t| t.tag != Tag::Pause).and_then(|t| start_of(t.sentence, chapter)).unwrap_or(0)
}
