//! Covers decoded at the size they're drawn, off the main thread and one at a time, as soon as the library is listed.
//! Scrolling then only draws them.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::time::SystemTime;

use asteria_shell::word::Picture;
use image::imageops::FilterType;
use slint::Image;

use crate::importer::Wake;
use crate::screen::image as shown;

/// Points on screen.
pub const SIZE: (f32, f32) = (150.0, 225.0);
pub const RADIUS: f32 = 6.0;

#[derive(Clone, Default)]
pub enum Cover {
    #[default]
    Unknown,
    /// The book has none, so its title stands in.
    None,
    Ready(Image),
}

#[derive(Default)]
struct Slot {
    cover: Cover,
    /// When the file drawn now was written; a replaced cover has a new date.
    date: Option<SystemTime>,
}

enum Found {
    Same,
    Missing,
    New(Picture, SystemTime),
}

pub struct Covers {
    slots: HashMap<String, Slot>,
    /// Which listing is being worked on. A newer one ends the work on the last.
    round: Arc<AtomicU64>,
    density: f32,
    say: Sender<(u64, String, Found)>,
    hear: Receiver<(u64, String, Found)>,
    wake: Wake,
    /// What a self-test counts to see each cover decoded once.
    pub decodes: usize,
}

impl Covers {
    pub fn new(wake: Wake) -> Covers {
        let (say, hear) = channel();
        Covers { slots: HashMap::new(), round: Arc::default(), density: 2.0, say, hear, wake, decodes: 0 }
    }

    pub fn of(&self, id: &str) -> Cover {
        self.slots.get(id).map(|s| s.cover.clone()).unwrap_or_default()
    }

    /// Brings the covers in line with these books, first book first. An old cover stays up until the new one is ready.
    pub fn load(&mut self, files: Vec<(String, PathBuf)>, density: f32) {
        if self.density != density {
            self.density = density;
            self.slots.values_mut().for_each(|slot| slot.date = None);
        }
        self.slots.retain(|id, _| files.iter().any(|(wanted, _)| wanted == id));
        let round = self.round.fetch_add(1, Ordering::Relaxed) + 1;
        let work: Vec<_> = files.into_iter().map(|(id, file)| {
            let date = self.slots.entry(id.clone()).or_default().date;
            (id, file, date)
        }).collect();
        let (say, wake, current) = (self.say.clone(), self.wake.clone(), self.round.clone());
        std::thread::spawn(move || {
            for (id, file, known) in work {
                if current.load(Ordering::Relaxed) != round {
                    return;
                }
                let _ = say.send((round, id, read(&file, known, density)));
                wake();
            }
        });
    }

    /// Returns whose covers changed.
    pub fn poll(&mut self) -> Vec<String> {
        let mut changed = Vec::new();
        while let Ok((round, id, found)) = self.hear.try_recv() {
            if round != self.round.load(Ordering::Relaxed) {
                continue;
            }
            let Some(slot) = self.slots.get_mut(&id) else { continue };
            match found {
                Found::Same => continue,
                Found::Missing => (slot.date, slot.cover) = (None, Cover::None),
                Found::New(picture, date) => {
                    self.decodes += 1;
                    (slot.date, slot.cover) = (Some(date), Cover::Ready(shown(&picture)));
                }
            }
            changed.push(id);
        }
        changed
    }
}

fn read(file: &Path, known: Option<SystemTime>, density: f32) -> Found {
    let Ok(date) = std::fs::metadata(file).and_then(|m| m.modified()) else { return Found::Missing };
    if Some(date) == known {
        return Found::Same;
    }
    match decode(file, density) {
        Some(picture) => Found::New(picture, date),
        None => Found::Missing,
    }
}

/// Fills the cover's shape, cut off evenly at the sides or at the top and bottom, with its corners already round: rounding
/// them on screen costs a layer for each, every frame.
fn decode(file: &Path, density: f32) -> Option<Picture> {
    let (width, height) = ((SIZE.0 * density).round() as u32, (SIZE.1 * density).round() as u32);
    let bytes = std::fs::read(file).ok()?;
    let whole = image::load_from_memory(&bytes).ok()?;
    let filled = whole.resize_to_fill(width, height, FilterType::Triangle).into_rgb8();
    let mut pixels: Vec<u8> = filled.pixels().flat_map(|p| [p.0[0], p.0[1], p.0[2], 255]).collect();
    round_corners(&mut pixels, width, height, RADIUS * density);
    Some(Picture { pixels, width, height, left: 0, top: 0 })
}

pub fn round_corners(pixels: &mut [u8], width: u32, height: u32, radius: f32) {
    let reach = (radius.ceil() as u32).min(width / 2).min(height / 2);
    for y in 0..reach {
        for x in 0..reach {
            // A quarter of a pixel at a time, how much of this one is inside the curve.
            let inside = (0..16).filter(|i| {
                let (dx, dy) = (radius - (x as f32 + (i % 4) as f32 / 4.0 + 0.125), radius - (y as f32 + (i / 4) as f32 / 4.0 + 0.125));
                dx <= 0.0 || dy <= 0.0 || dx * dx + dy * dy <= radius * radius
            }).count() as u32;
            if inside == 16 {
                continue;
            }
            for (x, y) in [(x, y), (width - 1 - x, y), (x, height - 1 - y), (width - 1 - x, height - 1 - y)] {
                let at = (y * width + x) as usize * 4;
                pixels[at..at + 4].iter_mut().for_each(|p| *p = (u32::from(*p) * inside / 16) as u8);
            }
        }
    }
}
