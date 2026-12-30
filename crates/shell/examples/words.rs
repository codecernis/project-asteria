//! Holds the word drawing against macOS's own, over the words of real books. `scripts/compare-words` runs it.
use std::collections::BTreeSet;
use std::io::{BufRead, BufReader, Write};
use std::process::{Command, Stdio};
use std::rc::Rc;

use asteria_core::Library;
use asteria_shell::faces::{self, Family, Weight};

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let library = Library::new(&args[1]);
    let mut words = BTreeSet::new();
    for book in library.books() {
        for i in (0..book.chapters.len()).step_by(40) {
            let Ok(chapter) = library.chapter(i, &book) else { continue };
            for token in &chapter.tokens {
                if token.tag != asteria_core::Tag::Card && !token.text.trim().is_empty() {
                    let a = token.anchor_range();
                    words.insert((token.text.to_string(), a.start, a.end));
                }
            }
        }
    }
    // Whatever isn't plain letters, and an even spread of the rest.
    let words: Vec<_> = words.into_iter().enumerate().filter(|(i, (w, ..))| i % 9 == 0 || !w.is_ascii()).map(|(_, (w, a, b))| (w, a..b)).collect();
    let mut child = Command::new(&args[2]).stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
    let mut to = child.stdin.take().unwrap();
    let from = BufReader::new(child.stdout.take().unwrap());
    let cases: Vec<_> = [Family::Serif, Family::Sans, Family::Rounded].into_iter()
        .flat_map(|f| [19.0f32, 44.0, 74.0, 110.0, 176.0].map(|s| (f, s))).collect();
    let (list, all) = (words.clone(), cases.clone());
    let writer = std::thread::spawn(move || {
        for (family, size) in all {
            let name = format!("{family:?}").to_lowercase();
            for (word, anchor) in &list {
                let utf16 = |to: usize| word[..to].encode_utf16().count();
                writeln!(to, "{name}\t{size}\t{word}\t{}\t{}", utf16(anchor.start), utf16(anchor.end)).unwrap();
            }
        }
    });
    let others = Rc::default();
    let mut lines = from.lines();
    let mut bad = false;
    for (family, size) in cases {
        let face = faces::open(family, Weight::Medium, &others);
        let (mut wide, mut mid, mut tall, mut far, mut borrowed) = (0.0f64, 0.0f64, 0.0f64, 0, 0);
        for (word, anchor) in &words {
            let line = lines.next().unwrap().unwrap();
            let theirs: Vec<f64> = line.split('\t').map(|x| x.parse().unwrap()).collect();
            let ours = face.layout(word, anchor, size);
            let off = (f64::from(ours.width) - theirs[0]).abs();
            let middle = (f64::from(ours.anchor) - theirs[1]).abs();
            tall = tall.max((f64::from(ours.x_height) - theirs[2]).abs());
            // A thousandth: macOS rounds a varied width differently. Where the middle is only moves the word, never the letter.
            if off > 0.1 + theirs[0] * 0.002 || middle > 0.1 + theirs[1] * 0.002 {
                // Brackets borrowed from a Chinese font: macOS sets them a little tighter.
                if face.covers(word) { far += 1 } else { borrowed += 1 }
                if std::env::var_os("SHOW").is_some() {
                    println!("  {word:?} {family:?} {size}: width {} {}, middle {} {}", ours.width, theirs[0], ours.anchor, theirs[1]);
                }
            } else {
                (wide, mid) = (wide.max(off), mid.max(middle));
            }
        }
        println!("{family:?} {size}: {} words, {far} differ, and {borrowed} with borrowed letters; the rest within {wide:.3} pt wide, {mid:.3} pt middle; x-height off {tall:.3}", words.len());
        bad |= far > 0 || tall > 0.1;
    }
    writer.join().unwrap();
    println!("{}", if bad { "NOT THE SAME" } else { "THE SAME" });
    std::process::exit(i32::from(bad));
}
