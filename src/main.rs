use speed_reader::{epub, pack, token::Tag};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::Instant;
use std::{env, fs};

const USAGE: &str = "usage: speed-reader-book import <file.epub>... [--samples DIR] [--keep-notes]

  --samples DIR   also save 3 cleaned chapters per book as text, to check by eye
  --keep-notes    leave footnotes and boilerplate in (for testing the cleaner)";

fn books_dir() -> Result<PathBuf, String> {
    let home = match env::var_os("SPEEDREADER_HOME") {
        Some(dir) => PathBuf::from(dir),
        None => PathBuf::from(env::var_os("HOME").ok_or("HOME is not set")?).join("Library/Application Support/SpeedReader"),
    };
    Ok(home.join("books"))
}

fn import(file: &Path, samples: Option<&Path>, keep_notes: bool) -> Result<(), String> {
    let began = Instant::now();
    let book = epub::read(file).and_then(|e| pack::compile(&e, keep_notes).map_err(|e| format!("{}: {e}", file.display())))?;
    let source = file.file_name().unwrap_or_default().to_string_lossy();
    pack::write(&book, &books_dir()?, &source)?;
    let seconds = began.elapsed().as_secs_f64();

    let count = |tag: Tag| book.chapters.iter().flat_map(|(_, t)| t).filter(|t| t.tag == tag).count();
    let words: usize = book.chapters.iter().map(|(_, t)| t.len()).sum();
    println!("Imported {} in {seconds:.2}s", book.title);
    println!("  {} chapters, {words} words, {} status windows", book.chapters.len(), count(Tag::Card));
    if !book.boilerplate.is_empty() {
        println!("  removed repeated lines: {}", book.boilerplate.join(" | "));
    }
    let cut: usize = book.chapters.iter().map(|(c, _)| c.cut_words).sum();
    if cut > 0 {
        let (worst, _) = book.chapters.iter().max_by_key(|(c, _)| c.cut_words).expect("has chapters");
        println!("  removed author's notes: {cut} words (longest: {} in \"{}\")", worst.cut_words, worst.title);
    }
    if let Some(dir) = samples {
        let dir = dir.join(&book.id);
        fs::create_dir_all(&dir).map_err(|e| format!("{}: {e}", dir.display()))?;
        let richest = (0..book.chapters.len())
            .max_by_key(|&i| book.chapters[i].1.iter().filter(|t| t.tag == Tag::Card).count())
            .unwrap_or(0);
        let mut picks = vec![0, richest, book.chapters.len() / 2, book.chapters.len() * 3 / 4];
        let mut seen = std::collections::HashSet::new();
        picks.retain(|i| seen.insert(*i));
        for i in picks.into_iter().take(3) {
            let file = dir.join(format!("{:04}.txt", i + 1));
            fs::write(&file, pack::readable(&book.chapters[i].0)).map_err(|e| format!("{}: {e}", file.display()))?;
        }
        println!("  samples in {}", dir.display());
    }
    Ok(())
}

fn main() -> ExitCode {
    let mut args = env::args().skip(1);
    let mut files = Vec::new();
    let (mut samples, mut keep_notes) = (None, false);
    if args.next().as_deref() != Some("import") {
        eprintln!("{USAGE}");
        return ExitCode::from(2);
    }
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--keep-notes" => keep_notes = true,
            "--samples" => match args.next() {
                Some(dir) => samples = Some(PathBuf::from(dir)),
                None => {
                    eprintln!("--samples needs a folder\n{USAGE}");
                    return ExitCode::from(2);
                }
            },
            a if a.starts_with("--") => {
                eprintln!("unknown option {a}\n{USAGE}");
                return ExitCode::from(2);
            }
            _ => files.push(PathBuf::from(arg)),
        }
    }
    if files.is_empty() {
        eprintln!("{USAGE}");
        return ExitCode::from(2);
    }
    let mut failed = false;
    for file in &files {
        if let Err(e) = import(file, samples.as_deref(), keep_notes) {
            eprintln!("error: {e}");
            failed = true;
        }
    }
    ExitCode::from(u8::from(failed))
}
