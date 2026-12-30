//! Watches one folder for new EPUBs and hands each over once. It knows nothing of the app: the owner says what to do with
//! files and where to keep `seen`. Like the importer, it never waits: something wakes the app, which calls `poll`.

use std::path::{Path, PathBuf};
use std::sync::mpsc::{Receiver, Sender, channel};

use asteria_core::WatchState;
use asteria_core::watch::Listing;

use crate::importer::Wake;
use crate::platform::FolderEvents;

/// Seconds before looking again when the library can't take files.
const RETRY: f64 = 5.0;

enum Heard {
    /// Something in the folder changed, or the folder itself is gone.
    Changed { gone: bool },
    Listed(Option<Listing>),
}

/// What a `poll` brought.
#[derive(Debug, Default, PartialEq)]
pub struct Looked {
    /// Whether the folder could be read, if it was looked at.
    pub there: Option<bool>,
    pub new: Vec<PathBuf>,
    /// `seen` is different and wants saving.
    pub seen: bool,
}

pub struct Watcher {
    pub folder: PathBuf,
    state: WatchState,
    wake: Wake,
    say: Sender<Heard>,
    hear: Receiver<Heard>,
    events: Option<FolderEvents>,
    checking: bool,
    /// Something changed while a look was running; look once more when it ends.
    again: bool,
    adopting: bool,
    look_at: Option<f64>,
}

impl Watcher {
    /// `adopt` marks what is there as seen, for a folder just switched on or chosen.
    pub fn new(folder: &Path, seen: Listing, adopt: bool, wake: Wake) -> Watcher {
        let (say, hear) = channel();
        let mut watcher = Watcher {
            folder: folder.into(), state: WatchState::new(seen), wake, say, hear, events: None, checking: false, again: false, adopting: adopt,
            look_at: None,
        };
        watcher.refresh();
        watcher
    }

    pub fn seen(&self) -> &Listing {
        self.state.seen()
    }

    /// Also when the app comes forward: the folder may have been deleted and made again, so listen afresh.
    pub fn refresh(&mut self) {
        let (say, wake) = (self.say.clone(), self.wake.clone());
        self.events = FolderEvents::new(&self.folder, move |gone| {
            let _ = say.send(Heard::Changed { gone });
            wake();
        });
        self.scan();
    }

    /// Off the main thread; a change while one runs asks for another after it.
    fn scan(&mut self) {
        if self.checking {
            self.again = true;
            return;
        }
        self.checking = true;
        let (folder, say, wake) = (self.folder.clone(), self.say.clone(), self.wake.clone());
        std::thread::spawn(move || {
            let _ = say.send(Heard::Listed(WatchState::scan(&folder)));
            wake();
        });
    }

    pub fn due(&self) -> Option<f64> {
        self.look_at
    }

    /// If files can't be taken now they stay unseen, and the next look asks again.
    pub fn poll(&mut self, now: f64, can_take: impl Fn() -> bool) -> Looked {
        let mut looked = Looked::default();
        while let Ok(heard) = self.hear.try_recv() {
            match heard {
                Heard::Changed { gone } => {
                    // A deleted or moved folder is no longer the one being listened to.
                    if gone {
                        self.events = None;
                    }
                    self.scan();
                }
                Heard::Listed(listing) => self.listed(listing, now, &can_take, &mut looked),
            }
        }
        if self.look_at.is_some_and(|at| now >= at) {
            self.look_at = None;
            self.scan();
        }
        looked
    }

    fn listed(&mut self, listing: Option<Listing>, now: f64, can_take: &impl Fn() -> bool, looked: &mut Looked) {
        self.checking = false;
        looked.there = Some(listing.is_some());
        if let Some(listing) = listing {
            if self.adopting {
                self.adopting = false;
                self.state.adopt(listing);
                looked.seen = true;
            } else if can_take() {
                let before = self.state.seen().clone();
                looked.new.extend(self.state.look(&listing, now).into_iter().map(|name| self.folder.join(name)));
                looked.seen |= *self.state.seen() != before;
            } else if !self.state.unseen(&listing).is_empty() {
                self.look_at = Some(now + RETRY);
            }
            if self.state.is_waiting() {
                self.look_at = Some(now + asteria_core::watch::GAP);
            }
        }
        if std::mem::take(&mut self.again) {
            self.scan();
        }
    }
}
