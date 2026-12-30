//! What the watched folder has been through, without any file events or timers: which files are new, and when a copy
//! has finished.

use std::collections::BTreeMap;
use std::fs;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

/// File name to "size-mtime".
pub type Listing = BTreeMap<String, String>;

/// Seconds between the two looks that must agree.
pub const GAP: f64 = 1.0;

pub struct WatchState {
    seen: Listing,
    /// The first look at each file that isn't seen yet, and when it was.
    waiting: BTreeMap<String, (String, f64)>,
    /// Seconds two looks must be apart to count.
    gap: f64,
}

impl WatchState {
    pub fn new(seen: Listing) -> WatchState {
        WatchState { seen, waiting: BTreeMap::new(), gap: GAP }
    }

    /// Files already handled.
    pub fn seen(&self) -> &Listing {
        &self.seen
    }

    pub fn is_waiting(&self) -> bool {
        !self.waiting.is_empty()
    }

    /// What a look would pick up, so a caller that can't hand files over knows whether to try again.
    pub fn unseen(&self, listing: &Listing) -> Vec<String> {
        listing.iter().filter(|(name, signature)| self.seen.get(*name) != Some(signature)).map(|(name, _)| name.clone()).collect()
    }

    /// Returns the files whose size and time are what they were a `gap` ago: the copy has stopped.
    /// A look sooner than that proves nothing, so it changes nothing.
    /// Names no longer there are dropped, so `seen` can't grow for ever.
    pub fn look(&mut self, listing: &Listing, now: f64) -> Vec<String> {
        self.seen.retain(|name, _| listing.contains_key(name));
        let mut ready = Vec::new();
        let mut next = BTreeMap::new();
        for name in self.unseen(listing) {
            let signature = listing[&name].clone();
            match self.waiting.remove(&name) {
                Some((before, at)) if before == signature => {
                    if now - at >= self.gap {
                        self.seen.insert(name.clone(), signature);
                        ready.push(name);
                    } else {
                        next.insert(name, (before, at));
                    }
                }
                _ => {
                    next.insert(name, (signature, now));
                }
            }
        }
        self.waiting = next;
        ready
    }

    /// Everything there now counts as handled.
    pub fn adopt(&mut self, listing: Listing) {
        self.seen = listing;
        self.waiting.clear();
    }

    /// The top level only: `.epub` in any case, no hidden files, no folders. `None` if it can't be read.
    pub fn scan(folder: &Path) -> Option<Listing> {
        let mut found = Listing::new();
        for entry in fs::read_dir(folder).ok()?.flatten() {
            let name = entry.file_name().to_string_lossy().into_owned();
            let epub = entry.path().extension().is_some_and(|e| e.eq_ignore_ascii_case("epub"));
            let Ok(about) = entry.metadata() else { continue };
            let (true, false, true, Ok(time)) = (epub, name.starts_with('.'), about.is_file(), about.modified()) else { continue };
            found.insert(name, format!("{}-{}", about.len(), millis(time)));
        }
        Some(found)
    }
}

/// Milliseconds since 1970, rounded as the Swift app rounds them: it keeps times as seconds since 2001, and the last
/// digit shows it. A different one would make every file in the folder look new to the other app.
fn millis(time: SystemTime) -> i64 {
    const TO_2001: f64 = 978_307_200.0;
    let (seconds, nanos) = match time.duration_since(UNIX_EPOCH) {
        Ok(after) => (after.as_secs() as f64, f64::from(after.subsec_nanos())),
        Err(before) => (-(before.duration().as_secs() as f64), -f64::from(before.duration().subsec_nanos())),
    };
    let since_2001 = seconds - TO_2001 + 1.0e-9 * nanos;
    ((since_2001 + TO_2001) * 1000.0) as i64
}
