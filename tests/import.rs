//! End to end: build a small EPUB, run the real command, look at the pack.

use std::path::{Path, PathBuf};
use std::process::{Command, Output};
use std::{env, fs};

struct Dir(PathBuf);

impl Dir {
    fn new(name: &str) -> Dir {
        let dir = env::temp_dir().join(format!("speed-reader-test-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        Dir(dir)
    }
}

impl Drop for Dir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn epub(dir: &Path, chapters: &[&str]) -> PathBuf {
    let src = dir.join("src");
    let _ = fs::remove_dir_all(&src);
    fs::create_dir_all(src.join("META-INF")).unwrap();
    fs::create_dir_all(src.join("OPS")).unwrap();
    fs::write(src.join("META-INF/container.xml"), r#"<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>"#).unwrap();
    let (mut items, mut refs) = (String::new(), String::new());
    for (i, body) in chapters.iter().enumerate() {
        fs::write(src.join(format!("OPS/ch {i}.xhtml")), format!("<html><head><title>x</title></head><body>{body}</body></html>")).unwrap();
        items += &format!(r#"<item id="c{i}" href="ch%20{i}.xhtml"/>"#);
        refs += &format!(r#"<itemref idref="c{i}"/>"#);
    }
    fs::write(src.join("OPS/book.opf"), format!("<package><metadata><dc:title>Tiny &amp; True</dc:title><dc:creator>A. Writer</dc:creator></metadata><manifest>{items}</manifest><spine>{refs}</spine></package>")).unwrap();
    let file = dir.join("tiny.epub");
    let _ = fs::remove_file(&file);
    assert!(Command::new("/usr/bin/zip").current_dir(&src).args(["-qr"]).arg(&file).arg(".").status().unwrap().success());
    file
}

fn run(home: &Path, file: &Path) -> Output {
    Command::new(env!("CARGO_BIN_EXE_speed-reader-book")).env("SPEEDREADER_HOME", home).arg("import").arg(file).output().unwrap()
}

fn books(home: &Path) -> Vec<PathBuf> {
    fs::read_dir(home.join("books")).map(|d| d.map(|e| e.unwrap().path()).collect()).unwrap_or_default()
}

#[test]
fn imports_and_reimports_in_place() {
    let dir = Dir::new("ok");
    let home = dir.0.join("home");
    let out = run(&home, &epub(&dir.0, &["<h1>One</h1><p>Hi “there”.</p>", "<h1>Two</h1><p>Bye.</p>"]));
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
    let first = books(&home);
    assert_eq!(first.len(), 1);
    let book = fs::read_to_string(first[0].join("book.json")).unwrap();
    assert!(book.contains(r#""format_version":1"#) && book.contains(r#""title":"Tiny & True""#), "{book}");
    assert_eq!(fs::read_dir(first[0].join("chapters")).unwrap().count(), 2);

    // A shorter new edition replaces the old one, with no stale chapters.
    assert!(run(&home, &epub(&dir.0, &["<h1>One</h1><p>Hi.</p>"])).status.success());
    assert_eq!(books(&home), first);
    assert_eq!(fs::read_dir(first[0].join("chapters")).unwrap().count(), 1);
}

#[test]
fn bad_files_fail_cleanly() {
    let dir = Dir::new("bad");
    let home = dir.0.join("home");
    let junk = dir.0.join("junk.epub");
    fs::write(&junk, "not a zip").unwrap();
    let empty = epub(&dir.0, &["<h1>Cover</h1>"]);
    for file in [junk, empty, dir.0.join("missing.epub")] {
        let out = run(&home, &file);
        assert_eq!(out.status.code(), Some(1), "{}", file.display());
        assert_eq!(String::from_utf8_lossy(&out.stderr).lines().count(), 1);
    }
    assert!(books(&home).is_empty());
}
