//! Everything on disk: packs in the books folder, reading places in `progress.json`, choices in `settings.json`.
//! The Swift app reads and writes the same files.

use crate::chapter_filter::fold;
use crate::pack::{BookInfo, Chapter};
use crate::platform;
use crate::position::Position;
use crate::settings::Settings;
use serde::de::{DeserializeOwned, Error as _};
use serde::{Deserialize, Deserializer, Serialize};
use serde_json::{Map, Value};
use std::cmp::Ordering;
use std::collections::{BTreeMap, HashSet};
use std::path::{Component, Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};
use std::{env, fs, io, process};
use unicode_normalization::UnicodeNormalization;

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Place {
    pub fraction: f64,
    pub position: Position,
    /// Seconds since the start of 2001, as Swift writes a date.
    pub updated: f64,
    /// This book's own speed. `None` in v1.1 files, which use `Progress.wpm`.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub wpm: Option<i64>,
}

/// Now, as `Place.updated` counts it.
pub fn now() -> f64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0.0, |d| d.as_secs_f64()) - 978_307_200.0
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Progress {
    /// Optional so a file from v1, which lacks the key, still loads.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub minimap_hidden: Option<bool>,
    pub places: BTreeMap<String, Place>,
    /// Only the v1.1 speed now, for books without their own.
    pub wpm: i64,
}

impl Default for Progress {
    fn default() -> Self {
        Progress { minimap_hidden: None, places: BTreeMap::new(), wpm: 300 }
    }
}

type Object = Map<String, Value>;

/// A whole number, also when it's written as 5.0, which Swift takes.
fn whole(v: &Value) -> Option<i64> {
    v.as_i64().or_else(|| v.as_f64().filter(|f| f.fract() == 0.0 && f.abs() < 9e15).map(|f| f as i64))
}

fn text(v: Option<&Value>) -> Option<String> {
    v?.as_str().map(str::to_owned)
}

impl Position {
    fn from_json(v: &Value) -> Option<Position> {
        let o = v.as_object()?;
        Some(Position {
            chapter: whole(o.get("chapter")?)?,
            chapter_title: text(o.get("chapterTitle"))?,
            context: o.get("context")?.as_array()?.iter().map(|w| text(Some(w))).collect::<Option<_>>()?,
            hash: text(o.get("hash"))?,
            paragraph: whole(o.get("paragraph")?)?,
            word: whole(o.get("word")?)?,
        })
    }
}

impl<'de> Deserialize<'de> for Position {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        Position::from_json(&Value::deserialize(d)?).ok_or_else(|| D::Error::custom("not a place in a book"))
    }
}

impl Place {
    fn from_json(v: &Value) -> Option<Place> {
        let o = v.as_object()?;
        Some(Place {
            fraction: o.get("fraction")?.as_f64()?,
            position: Position::from_json(o.get("position")?)?,
            updated: o.get("updated")?.as_f64()?,
            wpm: match o.get("wpm") {
                None | Some(Value::Null) => None,
                Some(v) => Some(whole(v)?),
            },
        })
    }
}

impl<'de> Deserialize<'de> for Place {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        Place::from_json(&Value::deserialize(d)?).ok_or_else(|| D::Error::custom("not a reading place"))
    }
}

impl Progress {
    /// `None` unless all of it makes sense.
    fn from_json(o: &Object) -> Option<Progress> {
        Some(Progress {
            wpm: whole(o.get("wpm")?)?,
            minimap_hidden: match o.get("minimapHidden") {
                None | Some(Value::Null) => None,
                Some(v) => Some(v.as_bool()?),
            },
            places: o.get("places")?.as_object()?.iter().map(|(k, v)| Some((k.clone(), Place::from_json(v)?))).collect::<Option<_>>()?,
        })
    }

    /// The parts of a damaged places file that still make sense: one bad entry doesn't take the others with it.
    fn salvage(data: &[u8]) -> Progress {
        let mut progress = Progress::default();
        let Ok(o) = serde_json::from_slice::<Object>(data) else { return progress };
        progress.wpm = o.get("wpm").and_then(whole).unwrap_or(progress.wpm);
        progress.minimap_hidden = o.get("minimapHidden").and_then(Value::as_bool);
        if let Some(places) = o.get("places").and_then(Value::as_object) {
            progress.places = places.iter().filter_map(|(k, v)| Some((k.clone(), Place::from_json(v)?))).collect();
        }
        progress
    }
}

impl<'de> Deserialize<'de> for Progress {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        Progress::from_json(&Object::deserialize(d)?).ok_or_else(|| D::Error::custom("not a file of reading places"))
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Access {
    Ready,
    ReadOnly,
    Missing,
}

/// What a file held, and what to tell the reader if it wasn't whole.
pub struct Opened<T> {
    pub value: T,
    pub problem: Option<String>,
}

const PROGRESS: &str = "progress.json";
const SETTINGS: &str = "settings.json";

#[derive(Clone, Debug)]
pub struct Library {
    root: PathBuf,
    /// Where the packs are: `library-folder` if it names one, else `books/` in the home.
    books_folder: PathBuf,
    /// Files that couldn't be read or copied when they were opened. Saving over them would lose what they hold.
    locked: HashSet<&'static str>,
}

/// A blank or absent file means no custom folder.
fn custom_folder(root: &Path) -> Option<PathBuf> {
    let text = fs::read_to_string(root.join("library-folder")).ok()?;
    let path = text.trim();
    (!path.is_empty()).then(|| path.into())
}

impl Library {
    pub fn new(root: impl Into<PathBuf>) -> Library {
        let root = root.into();
        let books_folder = custom_folder(&root).unwrap_or_else(|| root.join("books"));
        Library { root, books_folder, locked: HashSet::new() }
    }

    pub fn root(&self) -> &Path {
        &self.root
    }
    pub fn books_folder(&self) -> &Path {
        &self.books_folder
    }
    /// Where the packs go when no other folder is chosen.
    pub fn default_folder(&self) -> PathBuf {
        self.root.join("books")
    }

    /// Whether `path` is `folder` or lies within it, once symlinks are resolved.
    pub fn is_inside(path: &Path, folder: &Path) -> bool {
        resolved(path).starts_with(resolved(folder))
    }

    /// Whether the books folder can be used. A fresh home has no folder yet and is fine.
    pub fn access(&self) -> Access {
        if !self.books_folder.exists() {
            let known = custom_folder(&self.root).is_some() || !self.load_progress().places.is_empty();
            return if known { Access::Missing } else { Access::Ready };
        }
        if platform::writable(&self.books_folder) { Access::Ready } else { Access::ReadOnly }
    }

    /// `None` goes back to the default.
    pub fn set_books_folder(&mut self, folder: Option<&Path>) -> io::Result<()> {
        let file = self.root.join("library-folder");
        match folder {
            Some(folder) => {
                fs::create_dir_all(&self.root)?;
                write_whole(&file, folder.to_string_lossy().as_bytes())?;
            }
            None if file.exists() => fs::remove_file(&file)?,
            None => {}
        }
        self.books_folder = folder.map_or_else(|| self.default_folder(), Path::to_path_buf);
        Ok(())
    }

    pub fn pack_folder(&self, id: &str) -> PathBuf {
        self.books_folder.join(id)
    }

    pub fn cover(&self, id: &str) -> Option<PathBuf> {
        Some(self.pack_folder(id).join("cover.jpg")).filter(|file| file.exists())
    }

    /// Every readable book. A damaged pack is skipped rather than blocking the rest.
    pub fn books(&self) -> Vec<BookInfo> {
        let mut books: Vec<BookInfo> = fs::read_dir(&self.books_folder)
            .into_iter()
            .flatten()
            .flatten()
            .filter_map(|entry| {
                let name = entry.file_name().into_string().ok().filter(|n| !n.starts_with('.'))?;
                let book: BookInfo = serde_json::from_slice(&fs::read(entry.path().join("book.json")).ok()?).ok()?;
                // A folder copied in Finder holds another book's id, and deleting it would delete the other.
                (book.id == name && !book.chapters.is_empty()).then_some(book)
            })
            .collect();
        books.sort_by(|a, b| natural_order(&a.title, &b.title).then_with(|| a.id.cmp(&b.id)));
        books
    }

    pub fn chapter(&self, index: usize, book: &BookInfo) -> io::Result<Chapter> {
        let data = fs::read(self.pack_folder(&book.id).join(format!("chapters/{index:04}.json")))?;
        Ok(serde_json::from_slice(&data)?)
    }

    /// The first word of a chapter, for jumping there from the chapter list.
    pub fn start(&self, chapter: usize, book: &BookInfo) -> Option<Place> {
        if chapter >= book.chapters.len() {
            return None;
        }
        let c = self.chapter(chapter, book).ok()?;
        Some(Place { position: Position::new(chapter, &c, 0), fraction: book.fraction(chapter, 0.0), updated: now(), wpm: None })
    }

    // Places and settings

    pub fn settings(&self) -> Settings {
        fs::read(self.root.join(SETTINGS)).ok().and_then(|data| serde_json::from_slice(&data).ok()).unwrap_or_default()
    }

    pub fn load_progress(&self) -> Progress {
        let Ok(data) = fs::read(self.root.join(PROGRESS)) else { return Progress::default() };
        serde_json::from_slice(&data).unwrap_or_else(|_| Progress::salvage(&data))
    }

    /// For the app, which saves what it opened: a damaged file is copied first, and one that can't be read is locked.
    pub fn open_settings(&mut self) -> Opened<Settings> {
        let problem = self.check::<Settings>(SETTINGS, "Your settings");
        Opened { value: if self.locked.contains(SETTINGS) { Settings::default() } else { self.settings() }, problem }
    }

    /// The same for the reading places.
    pub fn open_progress(&mut self) -> Opened<Progress> {
        let problem = self.check::<Progress>(PROGRESS, "Your reading places");
        Opened { value: if self.locked.contains(PROGRESS) { Progress::default() } else { self.load_progress() }, problem }
    }

    fn check<T: DeserializeOwned>(&mut self, name: &'static str, what: &str) -> Option<String> {
        self.locked.remove(name);
        let data = match fs::read(self.root.join(name)) {
            Ok(data) => data,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return None,
            Err(_) => {
                self.locked.insert(name);
                return Some(format!("{what} couldn't be read, so nothing new will be saved over them. Quit Asteria and open it again."));
            }
        };
        if serde_json::from_slice::<T>(&data).is_ok() {
            return None;
        }
        match self.keep(&data, name) {
            Some(copy) => Some(format!("{what} were damaged. Asteria kept what it could, and a copy of the file in {copy}.")),
            None => {
                self.locked.insert(name);
                Some(format!("{what} are damaged and couldn't be copied, so nothing new will be saved over them."))
            }
        }
    }

    /// Puts a damaged file's bytes beside it under a name of their own, and returns the name. A copy already there will do.
    fn keep(&self, data: &[u8], name: &str) -> Option<String> {
        let base = name.replace(".json", ".damaged");
        let names: Vec<String> = fs::read_dir(&self.root).into_iter().flatten().flatten().filter_map(|e| e.file_name().into_string().ok()).collect();
        if let Some(same) = names.iter().find(|n| n.starts_with(&base) && fs::read(self.root.join(n)).is_ok_and(|d| d == data)) {
            return Some(same.clone());
        }
        let stamp = platform::local_stamp();
        let free = (1..=99)
            .map(|n| if n == 1 { format!("{base}-{stamp}.json") } else { format!("{base}-{stamp}-{n}.json") })
            .find(|n| !names.contains(n))?;
        write_whole(&self.root.join(&free), data).ok()?;
        Some(free)
    }

    pub fn save_settings(&self, settings: &Settings) -> io::Result<()> {
        self.write(settings, SETTINGS)
    }

    pub fn save_progress(&self, progress: &Progress) -> io::Result<()> {
        self.write(progress, PROGRESS)
    }

    fn write(&self, value: &impl Serialize, name: &str) -> io::Result<()> {
        if self.locked.contains(name) {
            return Err(io::Error::other(format!("{name} couldn't be read, so it was left as it is. Quit Asteria and open it again.")));
        }
        fs::create_dir_all(&self.root)?;
        write_whole(&self.root.join(name), &serde_json::to_vec_pretty(value)?)
    }
}

/// All of it or none: written beside the file, then swapped in.
fn write_whole(file: &Path, data: &[u8]) -> io::Result<()> {
    let name = file.file_name().unwrap_or_default().to_string_lossy();
    let temp = file.with_file_name(format!(".{name}.{}.tmp", process::id()));
    let done = fs::write(&temp, data).and_then(|()| fs::rename(&temp, file));
    if done.is_err() {
        let _ = fs::remove_file(&temp);
    }
    done
}

/// Symlinks resolved as far as the path exists: `/tmp/new` is `/private/tmp/new` before `new` is made.
fn resolved(path: &Path) -> PathBuf {
    let whole = env::current_dir().unwrap_or_default().join(path);
    let mut plain = PathBuf::new();
    for part in whole.components() {
        match part {
            Component::ParentDir => {
                plain.pop();
            }
            Component::CurDir => {}
            part => plain.push(part),
        }
    }
    for base in plain.ancestors() {
        if let Ok(real) = fs::canonicalize(base) {
            return real.join(plain.strip_prefix(base).unwrap_or(Path::new("")));
        }
    }
    plain
}

/// The order Finder would list titles in: numbers by size, accents and capitals only as a last resort.
fn natural_order(a: &str, b: &str) -> Ordering {
    /// Spaces, then marks in the order Unicode's collation gives them, then digits, then letters.
    fn rank(c: char) -> (u8, usize) {
        const MARKS: &str = "_-,;:!?.…'\"()[]{}@*/\\&#%`^+<=>|~$";
        match c {
            c if c.is_whitespace() => (0, 0),
            c if c.is_numeric() => (2, 0),
            c if c.is_alphabetic() => (3, 0),
            c => (1, MARKS.find(c).unwrap_or(MARKS.len())),
        }
    }
    fn number(chars: &mut std::iter::Peekable<std::str::Chars>) -> (usize, String) {
        let mut digits = String::new();
        while let Some(d) = chars.next_if(char::is_ascii_digit) {
            digits.push(d);
        }
        let digits = digits.trim_start_matches('0').to_owned();
        (digits.len(), digits)
    }
    /// Curly quotes, joined letters and wide digits as their plain twins.
    fn plain(title: &str) -> String {
        let mut out = String::new();
        for c in title.nfkd() {
            match c {
                '‘' | '’' => out.push('\''),
                '“' | '”' => out.push('"'),
                'æ' | 'Æ' => out.push_str("ae"),
                'œ' | 'Œ' => out.push_str("oe"),
                'ø' | 'Ø' => out.push('o'),
                'ß' => out.push_str("ss"),
                c => out.push(c),
            }
        }
        fold(&out)
    }
    let (x, y) = (plain(a), plain(b));
    let (mut p, mut q) = (x.chars().peekable(), y.chars().peekable());
    loop {
        let order = match (p.peek().copied(), q.peek().copied()) {
            (None, None) => break,
            (None, _) => Ordering::Less,
            (_, None) => Ordering::Greater,
            (Some(c), Some(d)) if c.is_ascii_digit() && d.is_ascii_digit() => number(&mut p).cmp(&number(&mut q)),
            (Some(c), Some(d)) => {
                p.next();
                q.next();
                rank(c).cmp(&rank(d)).then(c.cmp(&d))
            }
        };
        if order != Ordering::Equal {
            return order;
        }
    }
    // "2" comes before "02". Plain letters come before accented ones, then small before capital.
    let small = |s: &str| s.to_lowercase().nfd().collect::<String>();
    x.len().cmp(&y.len()).then_with(|| small(a).cmp(&small(b))).then_with(|| b.cmp(a))
}

#[cfg(test)]
mod tests {
    use super::natural_order;

    /// As macOS sorted these, with `localizedStandardCompare`, on 2026-12-30.
    #[test]
    fn titles_sort_as_finder_sorts_them() {
        let finder = [
            "’Tis",
            "“Quoted”",
            "(1) First",
            "[Main Story] A",
            "#1",
            "$5",
            "1 First",
            "1.5 x",
            "1.10 x",
            "2 Things",
            "4",
            "４",
            "10 Things",
            "A B",
            "A_B",
            "A-B",
            "AB",
            "aeon",
            "æon",
            "And",
            "apple",
            "Apple",
            "ápple",
            "book 2",
            "Book 2",
            "Book 02",
            "Book 10",
            "eclair",
            "Eclair",
            "Éclair",
            "I’m a",
            "I'm an Infinite Regressor",
            "Im an",
            "Omniscient Reader's Viewpoint",
            "Omniscient Reader's Viewpoint [Main Story]",
            "Omniscient Reader's Viewpoint [Sequel]",
            "ore",
            "Ore",
            "Øre",
            "Quoted",
            "Re Zero",
            "Re:Zero",
            "Re.Zero",
            "Strasse",
            "Straße",
            "the end",
            "The End",
            "Tis",
            "Vol 1",
            "Vol. 1",
            "Zebra",
            "Ж",
            "诡秘之主",
        ];
        let mut ours = finder;
        ours.reverse();
        ours.sort_by(|a, b| natural_order(a, b));
        assert_eq!(ours, finder);
    }
}
