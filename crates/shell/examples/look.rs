//! Draws a few words onto a page and writes a picture to look at, and says how long a word takes.
//!   cargo run --release -p asteria-shell --example look OUT.ppm
use std::rc::Rc;

use asteria_shell::faces::{self, Weight};
use asteria_shell::palette::MOCHA;
use asteria_shell::word::{Spot, Word};

fn main() {
    let words = [("extraordinary", 3), ("“fine,”", 2), ("AVATAR⸥", 1), ("【結■Affluent】", 4)];
    let (w, h) = (1920usize, 200usize);
    let others = Rc::default();
    let mut page = [(MOCHA.page >> 16) as u8, (MOCHA.page >> 8) as u8, MOCHA.page as u8].repeat(w * h * words.len() * 3);
    let (mut slowest, mut all, mut n) = (0.0f64, 0.0f64, 0);
    for (f, family) in faces::ALL.into_iter().enumerate() {
        let face = faces::open(family, Weight::Medium, &others);
        for (i, (text, at)) in words.iter().enumerate() {
            face.prepare(text);
            let (start, c) = text.char_indices().nth(*at).unwrap();
            let word = Word { text, anchor: start..start + c.len_utf8(), ink: MOCHA.text, anchor_ink: MOCHA.place };
            let spot = Spot { width: 960.0, anchor_x: 403.0, centre_y: 50.0, size: 74.0, density: 2.0 };
            let _ = face.draw(&word, spot);
            for _ in 0..200 {
                let t = std::time::Instant::now();
                std::hint::black_box(face.draw(&word, spot));
                let t = t.elapsed().as_secs_f64() * 1000.0;
                (slowest, all, n) = (slowest.max(t), all + t, n + 1);
            }
            let p = face.draw(&word, spot).unwrap();
            for y in 0..p.height as usize {
                for x in 0..p.width as usize {
                    let from = &p.pixels[(y * p.width as usize + x) * 4..][..4];
                    let (px, py) = (p.left as usize + x, (f * words.len() + i) * h + (p.top + y as i32).max(0) as usize);
                    let Some(to) = page.get_mut((py * w + px) * 3..(py * w + px) * 3 + 3) else { continue };
                    for k in 0..3 {
                        to[k] = from[k] + (u32::from(to[k]) * (255 - u32::from(from[3])) / 255) as u8;
                    }
                }
            }
        }
    }
    println!("a word takes {:.2} ms, {slowest:.2} at worst", all / n as f64);
    let mut out = format!("P6 {w} {} 255\n", h * words.len() * 3).into_bytes();
    out.extend(page);
    std::fs::write(std::env::args().nth(1).expect("a file to write"), out).unwrap();
}
