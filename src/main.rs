use asteria::{because, cover, epub, pack, token::Tag};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::Instant;
use std::{env, fs};

const USAGE: &str = "usage: asteria-book import [--books DIR] [--porcelain] [--no-replace] <file.epub>... [--samples DIR] [--keep-notes]
       asteria-book tidy [--books DIR]

  --books DIR     the library folder (default: the one in library-folder, else <home>/books)
  --porcelain     print only machine-readable progress lines on stdout
  --no-replace    leave a book that is already in the library alone (exit 3)
  --samples DIR   also save 3 cleaned chapters per book as text, to check by eye
  --keep-notes    leave footnotes and boilerplate in (for testing the cleaner)";

#[derive(Default)]
struct Opts {
    books: Option<PathBuf>,
    porcelain: bool,
    no_replace: bool,
    samples: Option<PathBuf>,
    keep_notes: bool,
}

#[cfg(not(target_os = "linux"))]
fn default_home() -> Result<PathBuf, String> {
    Ok(PathBuf::from(env::var_os("HOME").ok_or("HOME is not set")?).join("Library/Application Support/Asteria"))
}

/// As `Library.standard` in the app has it. A relative `XDG_DATA_HOME` counts as none, which is the standard's own rule.
#[cfg(target_os = "linux")]
fn default_home() -> Result<PathBuf, String> {
    if let Some(data) = env::var_os("XDG_DATA_HOME").map(PathBuf::from).filter(|d| d.is_absolute()) {
        return Ok(data.join("asteria"));
    }
    Ok(PathBuf::from(env::var_os("HOME").ok_or("HOME is not set")?).join(".local/share/asteria"))
}

/// The library folder: `--books`, else the path in `<home>/library-folder`, else `<home>/books`.
fn books_dir(flag: Option<&Path>) -> Result<PathBuf, String> {
    if let Some(dir) = flag {
        return Ok(dir.to_path_buf());
    }
    let home = match env::var_os("ASTERIA_HOME") {
        Some(dir) => PathBuf::from(dir),
        None => default_home()?,
    };
    let chosen = fs::read_to_string(home.join("library-folder")).unwrap_or_default();
    match chosen.trim() {
        "" => Ok(home.join("books")),
        // Such as a drive that isn't plugged in. Don't quietly make a new one.
        dir if !Path::new(dir).is_dir() => Err(format!("Can't find the library folder {dir}.")),
        dir => Ok(PathBuf::from(dir)),
    }
}

/// One porcelain line, out at once.
fn say(o: &Opts, line: String) {
    if o.porcelain {
        println!("{line}");
        let _ = std::io::stdout().flush();
    }
}

/// Titles sit on one tab-separated line, and mustn't steer the terminal.
fn one_line(s: &str) -> String {
    s.chars().map(|c| if c.is_control() { ' ' } else { c }).collect()
}

enum Outcome {
    Done,
    Exists,
}

fn import(file: &Path, o: &Opts, books: &Path) -> Result<Outcome, String> {
    let began = Instant::now();
    let e = epub::read(file)?;
    let id = pack::book_id(&e.title, &e.author);
    let title = one_line(&e.title);
    say(o, format!("book {id}\t{title}"));
    if o.no_replace && books.join(&id).exists() {
        say(o, format!("exists {id}\t{title}"));
        return Ok(Outcome::Exists);
    }
    say(o, "progress 10".into());
    let book = pack::compile(&e, o.keep_notes)?;
    say(o, "progress 50".into());
    let cover_file = e.scratch.0.join("cover.jpg");
    let has_cover = cover::make(&e, &cover_file);
    say(o, "progress 80".into());
    let source = file.file_name().unwrap_or_default().to_string_lossy();
    let source_path = fs::canonicalize(file).map_err(|_| "This file can't be found.")?;
    pack::write(&book, books, &source, &source_path.to_string_lossy(), has_cover.then_some(cover_file.as_path()))?;
    say(o, "progress 100".into());
    say(o, format!("done {id}\t{title}"));
    if o.porcelain {
        return Ok(Outcome::Done);
    }
    let seconds = began.elapsed().as_secs_f64();

    let count = |tag: Tag| book.chapters.iter().flat_map(|(_, t)| t).filter(|t| t.tag == tag).count();
    let words: usize = book.chapters.iter().map(|(_, t)| t.len()).sum();
    println!("Imported {title} in {seconds:.2}s");
    println!("  {} chapters, {words} words, {} status windows", book.chapters.len(), count(Tag::Card));
    if !book.boilerplate.is_empty() {
        println!("  removed repeated lines: {}", one_line(&book.boilerplate.join(" | ")));
    }
    let cut: usize = book.chapters.iter().map(|(c, _)| c.cut_words).sum();
    if cut > 0 {
        let (worst, _) = book.chapters.iter().max_by_key(|(c, _)| c.cut_words).expect("has chapters");
        println!("  removed author's notes: {cut} words (longest: {} in \"{}\")", worst.cut_words, one_line(&worst.title));
    }
    if let Some(dir) = o.samples.as_deref() {
        let dir = dir.join(&book.id);
        fs::create_dir_all(&dir).map_err(|e| because("The samples folder can't be written to", &e))?;
        let richest = (0..book.chapters.len())
            .max_by_key(|&i| book.chapters[i].1.iter().filter(|t| t.tag == Tag::Card).count())
            .unwrap_or(0);
        let mut picks = vec![0, richest, book.chapters.len() / 2, book.chapters.len() * 3 / 4];
        let mut seen = std::collections::HashSet::new();
        picks.retain(|i| seen.insert(*i));
        for i in picks.into_iter().take(3) {
            let file = dir.join(format!("{:04}.txt", i + 1));
            fs::write(&file, pack::readable(&book.chapters[i].0)).map_err(|e| because("The samples folder can't be written to", &e))?;
        }
        println!("  samples in {}", dir.display());
    }
    Ok(Outcome::Done)
}

fn main() -> ExitCode {
    let mut args = env::args().skip(1);
    let command = args.next().unwrap_or_default();
    let mut files = Vec::new();
    let mut o = Opts::default();
    if command != "import" && command != "tidy" {
        eprintln!("{USAGE}");
        return ExitCode::from(2);
    }
    while let Some(arg) = args.next() {
        let value = |args: &mut dyn Iterator<Item = String>, flag: &str| {
            let v = args.next();
            if v.is_none() {
                eprintln!("{flag} needs a folder\n{USAGE}");
            }
            v.map(PathBuf::from)
        };
        match arg.as_str() {
            "--keep-notes" if command == "import" => o.keep_notes = true,
            "--porcelain" if command == "import" => o.porcelain = true,
            "--no-replace" if command == "import" => o.no_replace = true,
            "--samples" if command == "import" => match value(&mut args, &arg) {
                Some(dir) => o.samples = Some(dir),
                None => return ExitCode::from(2),
            },
            "--books" => match value(&mut args, &arg) {
                Some(dir) => o.books = Some(dir),
                None => return ExitCode::from(2),
            },
            a if a.starts_with("--") => {
                eprintln!("unknown option {a}\n{USAGE}");
                return ExitCode::from(2);
            }
            _ => files.push(PathBuf::from(arg)),
        }
    }
    if (command == "import") == files.is_empty() {
        eprintln!("{USAGE}");
        return ExitCode::from(2);
    }
    let books = match books_dir(o.books.as_deref()) {
        Ok(dir) => dir,
        Err(e) => {
            say(&o, format!("failed {}", one_line(&e)));
            eprintln!("error: {e}");
            return ExitCode::from(1);
        }
    };
    pack::tidy(&books);
    let (mut failed, mut existed) = (false, false);
    for file in &files {
        match import(file, &o, &books) {
            Ok(Outcome::Done) => {}
            Ok(Outcome::Exists) => {
                existed = true;
                if !o.porcelain {
                    eprintln!("error: {}: This book is already in the library.", one_line(&file.file_name().unwrap_or_default().to_string_lossy()));
                }
            }
            Err(e) => {
                failed = true;
                if o.porcelain {
                    say(&o, format!("failed {}", one_line(&e)));
                } else {
                    eprintln!("error: {}: {e}", one_line(&file.file_name().unwrap_or_default().to_string_lossy()));
                }
            }
        }
    }
    ExitCode::from(if failed { 1 } else if existed { 3 } else { 0 })
}
