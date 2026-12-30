//! Keeps the current and next chapters ready, so turning to a new chapter doesn't cost a frame.

use std::cell::RefCell;
use std::collections::{BTreeSet, HashMap};
use std::rc::Rc;
use std::sync::mpsc::{Receiver, channel};

use asteria_core::{BookInfo, Chapter, Library};

/// A chapter read on another thread, with the letters in it that a reading font may lack.
type Read = Option<(Chapter, BTreeSet<char>)>;

pub struct Chapters {
    library: Library,
    book: BookInfo,
    state: RefCell<State>,
}

#[derive(Default)]
struct State {
    ready: HashMap<usize, Rc<Chapter>>,
    coming: Option<(usize, Receiver<Read>)>,
    letters: BTreeSet<char>,
}

impl Chapters {
    pub fn new(library: Library, book: BookInfo) -> Rc<Self> {
        Rc::new(Chapters { library, book, state: RefCell::default() })
    }

    pub fn load(&self, index: usize) -> Option<Rc<Chapter>> {
        let mut state = self.state.borrow_mut();
        let state = &mut *state;
        if let Some((coming, from)) = &state.coming {
            // Half read already: quicker to wait for it than to start again. Anything else is let go once it's done.
            let done = if *coming == index && !state.ready.contains_key(&index) { from.recv().ok() } else { from.try_recv().ok() };
            if let Some(read) = done {
                let at = *coming;
                state.keep(at, read);
                state.coming = None;
            }
        }
        let known = state.ready.get(&index).cloned();
        let chapter = known.or_else(|| {
            let read = read(&self.library, &self.book, index);
            state.keep(index, read);
            state.ready.get(&index).cloned()
        });
        state.ready.retain(|&i, _| i.abs_diff(index) <= 1);
        let next = index + 1;
        if chapter.is_some() && next < self.book.chapters.len() && !state.ready.contains_key(&next)
            && state.coming.as_ref().is_none_or(|(i, _)| *i != next)
        {
            let (send, receive) = channel();
            let (library, book) = (self.library.clone(), self.book.clone());
            std::thread::spawn(move || send.send(read(&library, &book, next)));
            state.coming = Some((next, receive));
        }
        chapter
    }

    /// The letters outside plain English met since this was last asked, for the fonts to look up before they're needed.
    pub fn letters(&self) -> BTreeSet<char> {
        std::mem::take(&mut self.state.borrow_mut().letters)
    }
}

impl State {
    fn keep(&mut self, index: usize, read: Read) {
        if let Some((chapter, letters)) = read {
            self.ready.insert(index, Rc::new(chapter));
            self.letters.extend(letters);
        }
    }
}

fn read(library: &Library, book: &BookInfo, index: usize) -> Read {
    let chapter = library.chapter(index, book).ok()?;
    let letters = chapter.tokens.iter().flat_map(|t| t.text.chars()).filter(|c| !c.is_ascii()).collect();
    Some((chapter, letters))
}
