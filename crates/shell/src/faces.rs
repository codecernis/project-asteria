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

/// Regular is for text on a page, medium for the one big word and headings, semibold for a cover made from a title.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Weight {
    Regular,
    Medium,
    Semibold,
}

/// The system's font, or the bundled one that stands in for it.
pub fn open(family: Family, weight: Weight, others: &Rc<Others>) -> Typeface {
    Typeface::new(system(family, weight).unwrap_or_else(|| bundled(family, weight)), others.clone())
}

pub fn system(family: Family, weight: Weight) -> Option<Face> {
    if !cfg!(target_os = "macos") {
        // Serif and Rounded are the bundled ones by design; Sans is whatever this desktop uses.
        let weight = match weight {
            Weight::Regular => 400.0,
            Weight::Medium => 500.0,
            Weight::Semibold => 600.0,
        };
        return if family == Family::Sans { Face::desktop_sans(weight) } else { None };
    }
    let (file, medium) = match family {
        Family::Serif => ("NewYork.ttf", 496.0),
        Family::Sans => ("SFNS.ttf", 510.0),
        Family::Rounded => ("SFNSRounded.ttf", 508.0),
    };
    let weight = match weight {
        Weight::Regular => 400.0,
        Weight::Medium => medium,
        Weight::Semibold => 590.0,
    };
    Face::open(&Path::new("/System/Library/Fonts").join(file), weight)
}

pub fn bundled(family: Family, weight: Weight) -> Face {
    let bytes = if family == Family::Serif { LITERATA } else { NUNITO };
    let weight = match weight {
        Weight::Regular => 400.0,
        Weight::Medium => 500.0,
        Weight::Semibold => 600.0,
    };
    Face::from_bytes(bytes, 0, weight).expect("a bundled font opens")
}
