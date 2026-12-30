//! The three reading fonts: a serif, a sans and a rounded one.
//!
//! On a Mac they're macOS's own, New York, San Francisco and its rounded cut, at the weights AppKit gives "medium".
//! Elsewhere, or if macOS ever moves them, they're the bundled ones.

use std::path::Path;
use std::rc::Rc;

use crate::word::{Face, Others, Typeface};

/// Both under the SIL Open Font License; the licences are beside the files.
pub const LITERATA: &[u8] = include_bytes!("../../../linux/fonts/Literata.ttf");
pub const NUNITO: &[u8] = include_bytes!("../../../linux/fonts/Nunito.ttf");

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Family {
    Serif,
    Sans,
    Rounded,
}

pub const ALL: [Family; 3] = [Family::Serif, Family::Sans, Family::Rounded];

/// The system's font, or the bundled one that stands in for it.
pub fn open(family: Family, others: &Rc<Others>) -> Typeface {
    Typeface::new(system(family).unwrap_or_else(|| bundled(family)), others.clone())
}

pub fn system(family: Family) -> Option<Face> {
    if !cfg!(target_os = "macos") {
        return None;
    }
    let (file, weight) = match family {
        Family::Serif => ("NewYork.ttf", 496.0),
        Family::Sans => ("SFNS.ttf", 510.0),
        Family::Rounded => ("SFNSRounded.ttf", 508.0),
    };
    Face::open(&Path::new("/System/Library/Fonts").join(file), weight)
}

pub fn bundled(family: Family) -> Face {
    let bytes = if family == Family::Serif { LITERATA } else { NUNITO };
    Face::from_bytes(bytes, 0, 500.0).expect("a bundled font opens")
}
