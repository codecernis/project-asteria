//! The Rust side of `scripts/compare-rules`. Prints what `proof/compare/main.swift` prints, line for line.

use asteria_core::*;
use asteria_core::{chapter_filter, sample, stable_hash::stable_hash};
use std::cell::RefCell;
use std::collections::HashMap;
use std::io::{BufWriter, Write};
use std::path::PathBuf;
use std::rc::Rc;

fn bits(x: f64) -> String {
    format!("{:x}", x.to_bits())
}

fn place(p: &Position) -> String {
    let mut parts = vec![p.chapter.to_string(), p.paragraph.to_string(), p.word.to_string(), p.hash.clone(), p.chapter_title.clone()];
    parts.extend(p.context.iter().cloned());
    parts.join("|")
}

struct Hash(u64);

impl Hash {
    fn new() -> Hash {
        Hash(0xcbf2_9ce4_8422_2325)
    }
    fn add(&mut self, x: f64) {
        self.0 = (self.0 ^ x.to_bits()).wrapping_mul(0x0100_0000_01b3);
    }
}

fn main() -> std::io::Result<()> {
    let home = PathBuf::from(std::env::args_os().nth(1).expect("a library's home folder"));
    // One book's id, or "rest" for what isn't about a book.
    let only = std::env::args().nth(2).expect("a book's id, or rest");
    let library = Library::new(&home);
    let mut out = BufWriter::with_capacity(1 << 20, std::io::stdout().lock());
    for book in library.books().into_iter().filter(|b| b.id == only) {
        writeln!(out, "book {} {} {}", book.id, book.title, book.chapters.len())?;
        let cache: RefCell<HashMap<usize, Rc<Chapter>>> = RefCell::default();
        let (lib, info) = (library.clone(), book.clone());
        let load = Rc::new(move |i: usize| {
            let mut cache = cache.borrow_mut();
            if let Some(c) = cache.get(&i) {
                return Some(c.clone());
            }
            if cache.len() > 40 {
                cache.clear();
            }
            let c = Rc::new(lib.chapter(i, &info).ok()?);
            cache.insert(i, c.clone());
            Some(c)
        });
        let reader = || {
            let load = load.clone();
            Reader::new(book.clone(), None, 400, move |i| load(i)).unwrap()
        };
        let mut r = reader();
        r.play(0.0);
        let mut n = 0;
        while r.playing() {
            let anchor = r.token().anchor_range();
            let blank = if r.blank(r.deadline() - 0.12) { "blank" } else { "-" };
            writeln!(out, "{} {} {} {} {} {blank}", r.chapter_index(), r.index(), bits(r.deadline()), anchor.start, anchor.end)?;
            if n % 97 == 0 {
                let left = [r.chapter_fraction(), r.book_fraction(), r.seconds_left_in_chapter(), r.seconds_left_in_book()];
                writeln!(out, "left {}", left.map(bits).join(" "))?;
            }
            n += 1;
            r.tick(r.deadline(), 0.0);
        }
        writeln!(out, "end {} {} {n} {}", r.chapter_index(), r.index(), if r.at_end() { "end" } else { "-" })?;

        for i in 0..book.chapters.len() {
            let c = load(i).unwrap();
            for pacing in [Pacing { pauses: Pauses::Short, cards: Cards::Shorter }, Pacing { pauses: Pauses::Long, cards: Cards::Longer }] {
                let mut h = Hash::new();
                c.paced(pacing).tokens.iter().for_each(|t| h.add(t.weight));
                writeln!(out, "paced {i} {:x}", h.0)?;
            }
            let map = MinimapLayout::new(c.clone(), 110.0, Metrics::strip());
            let mut h = Hash::new();
            for t in 0..c.tokens.len() {
                for r in map.rects(t).chain([map.band(t)]) {
                    [r.x, r.y, r.width, r.height].into_iter().for_each(|x| h.add(x));
                }
            }
            writeln!(out, "map {i} {} {:x}", bits(map.height), h.0)?;
            for t in (0..c.tokens.len()).step_by(60) {
                let p = Position::new(i, &c, t);
                let at = p.resolve(&book, &*load).unwrap();
                writeln!(out, "place {} {} {}", place(&p), at.0, at.1)?;
            }
            if i % 5 == 0 {
                let mut p = Position::new(i, &c, c.tokens.len() / 2);
                p.chapter = i as i64 + 2;
                p.hash = "edited".into();
                let at = p.resolve(&book, &*load).unwrap();
                writeln!(out, "moved {} {}", at.0, at.1)?;
            }
            if i % 7 == 0 {
                let mut r = reader();
                r.go_to_chapter(i);
                let mut steps = 0;
                while r.chapter_index() == i && steps < 5000 {
                    let was = r.index();
                    r.skip(0.0);
                    if r.index() == was && r.chapter_index() == i {
                        break;
                    }
                    writeln!(out, "skip {} {}", r.chapter_index(), r.index())?;
                    steps += 1;
                }
                for _ in 0..(steps + 2).min(400) {
                    r.rewind(0.0);
                    writeln!(out, "rewind {} {}", r.chapter_index(), r.index())?;
                }
                r.jump_chapter(1, 0.0);
                writeln!(out, "next {} {}", r.chapter_index(), r.index())?;
                r.jump_chapter(-1, 0.0);
                writeln!(out, "previous {} {}", r.chapter_index(), r.index())?;
                r.go_back();
                writeln!(out, "back {} {}", r.chapter_index(), r.index())?;
            }
        }
        let titles: Vec<&str> = book.chapters.iter().map(|c| c.title.as_str()).collect();
        for query in ["1", "12", "100", "the", "chapter 5", "episode", "’", "é", "(3)", "zzz"] {
            let found: Vec<String> = chapter_filter::matches(query, &titles).iter().map(usize::to_string).collect();
            writeln!(out, "find {query} {}", found.join(","))?;
        }
    }
    if only != "rest" {
        return out.flush();
    }
    let titles: Vec<String> = library.books().into_iter().map(|b| b.title).collect();
    writeln!(out, "books {}", titles.join("|"))?;
    for name in ["", "a", "Épée", "诡秘之主", "lord-of-the-mysteries-b6587d"] {
        writeln!(out, "hash {:x}", stable_hash(name))?;
    }
    for (name, signature) in WatchState::scan(&home.join("watched")).unwrap_or_default() {
        writeln!(out, "file {name} {signature}")?;
    }
    for t in sample::chapter().tokens {
        writeln!(out, "sample {} {} {} {}", t.text, t.anchor, bits(t.weight), t.sentence)?;
    }
    out.flush()
}
