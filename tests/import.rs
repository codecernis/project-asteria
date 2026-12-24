//! End to end: build a small EPUB, run the real command, look at the pack.

use std::path::{Path, PathBuf};
use std::process::{Command, Output};
use std::{env, fs};

struct Dir(PathBuf);

impl Dir {
    fn new(name: &str) -> Dir {
        let dir = env::temp_dir().join(format!("asteria-test-{name}-{}", std::process::id()));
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
    Spec::default().build(dir, chapters)
}

/// Everything an EPUB can vary in these tests. Strings go into the package file as they are.
#[derive(Default)]
struct Spec<'a> {
    metadata: &'a str,
    manifest: &'a str,
    guide: &'a str,
    files: Vec<(&'a str, Vec<u8>)>,
    stored: bool,
    /// Blank means "Tiny & True".
    title: &'a str,
    /// Write the package file as UTF-16.
    utf16: bool,
}

impl Spec<'_> {
    fn build(&self, dir: &Path, chapters: &[&str]) -> PathBuf {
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
        for (name, bytes) in &self.files {
            let path = src.join(name);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, bytes).unwrap();
        }
        let (m, g) = (self.manifest, self.guide);
        let meta = self.metadata;
let title = if self.title.is_empty() { "Tiny &amp; True" } else { self.title };
        let opf = format!("<package><metadata><dc:title>{title}</dc:title><dc:creator>A. Writer</dc:creator>{meta}</metadata><manifest>{items}{m}</manifest><spine>{refs}</spine><guide>{g}</guide></package>");
        fs::write(src.join("OPS/book.opf"), if self.utf16 { utf16(&opf) } else { opf.into_bytes() }).unwrap();
        let file = dir.join("tiny.epub");
        let _ = fs::remove_file(&file);
        let level = if self.stored { "-0qr" } else { "-qr" };
        assert!(Command::new("/usr/bin/zip").current_dir(&src).arg(level).arg(&file).arg(".").status().unwrap().success());
        file
    }
}

/// Little-endian, with the mark that says so.
fn utf16(s: &str) -> Vec<u8> {
    "\u{feff}".chars().chain(s.chars()).collect::<String>().encode_utf16().flat_map(u16::to_le_bytes).collect()
}

/// A picture of the given size, made by `sips` from a BMP.
fn picture(dir: &Path, w: u32, h: u32, ext: &str) -> Vec<u8> {
    let row = (w * 3).div_ceil(4) * 4;
    let mut bmp = b"BM".to_vec();
    for v in [54 + row * h, 0, 54, 40, w, h] {
        bmp.extend(v.to_le_bytes());
    }
    bmp.extend([1, 0, 24, 0]);
    for v in [0, row * h, 2835, 2835, 0, 0] {
        bmp.extend(v.to_le_bytes());
    }
    for y in 0..h {
        for x in 0..row {
            bmp.push(((x * 7 + y * 3) % 251) as u8);
        }
    }
    let (from, to) = (dir.join(format!("p{w}x{h}.bmp")), dir.join(format!("p{w}x{h}.{ext}")));
    fs::write(&from, bmp).unwrap();
    let made = if cfg!(target_os = "linux") {
        Command::new("convert").arg(&from).arg(&to).output()
    } else {
        Command::new("/usr/bin/sips").args(["-s", "format", ext]).arg(&from).arg("--out").arg(&to).output()
    };
    assert!(made.unwrap().status.success());
    fs::read(to).unwrap()
}

/// Width and height of a picture, as `sips` reads them.
fn size(file: &Path) -> (u32, u32) {
    if cfg!(target_os = "linux") {
        // ImageMagick won't look at a huge one, but a PNG says its size in its first bytes.
        let bytes = fs::read(file).unwrap_or_default();
        if bytes.starts_with(b"\x89PNG") {
            let side = |at: usize| u32::from_be_bytes(bytes[at..at + 4].try_into().unwrap());
            return (side(16), side(20));
        }
        let out = Command::new("identify").args(["-format", "%w %h"]).arg(file).output().unwrap();
        let text = String::from_utf8_lossy(&out.stdout).into_owned();
        let mut sides = text.split(' ').map(|n| n.parse().unwrap_or(0));
        return (sides.next().unwrap_or(0), sides.next().unwrap_or(0));
    }
    let out = Command::new("/usr/bin/sips").args(["-g", "pixelWidth", "-g", "pixelHeight"]).arg(file).output().unwrap();
    let text = String::from_utf8_lossy(&out.stdout).into_owned();
    let get = |key: &str| text.lines().find_map(|l| l.trim().strip_prefix(key)).and_then(|v| v.trim_start_matches(':').trim().parse().ok()).unwrap_or(0);
    (get("pixelWidth"), get("pixelHeight"))
}

fn command(home: &Path) -> Command {
    let mut c = Command::new(env!("CARGO_BIN_EXE_asteria-book"));
    c.env("ASTERIA_HOME", home).env("TMPDIR", home.with_file_name("tmp"));
    fs::create_dir_all(home.with_file_name("tmp")).unwrap();
    c
}

fn run(home: &Path, file: &Path) -> Output {
    command(home).arg("import").arg(file).output().unwrap()
}

fn run_with(home: &Path, args: &[&str], file: &Path) -> Output {
    command(home).arg("import").args(args).arg(file).output().unwrap()
}

fn out_lines(out: &Output) -> Vec<String> {
    String::from_utf8_lossy(&out.stdout).lines().map(String::from).collect()
}

fn err_text(out: &Output) -> String {
    String::from_utf8_lossy(&out.stderr).into_owned()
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

const CHAPTER: &str = "<h1>One</h1><p>Hi there.</p>";

fn dead_pid() -> u32 {
    let mut child = Command::new("/usr/bin/true").spawn().unwrap();
    let pid = child.id();
    child.wait().unwrap();
    pid
}

fn names(dir: &Path) -> Vec<String> {
    let mut v: Vec<String> = fs::read_dir(dir).map(|d| d.map(|e| e.unwrap().file_name().to_string_lossy().into_owned()).collect()).unwrap_or_default();
    v.sort();
    v
}

#[test]
fn porcelain_reports_a_book() {
    let dir = Dir::new("porcelain");
    let home = dir.0.join("home");
    let out = run_with(&home, &["--porcelain"], &epub(&dir.0, &[CHAPTER]));
    assert!(out.status.success(), "{}", err_text(&out));
    let lines = out_lines(&out);
    let id = books(&home)[0].file_name().unwrap().to_string_lossy().into_owned();
    assert_eq!(lines.first().unwrap(), &format!("book {id}\tTiny & True"));
    assert_eq!(lines.last().unwrap(), &format!("done {id}\tTiny & True"));
    let progress: Vec<u32> = lines[1..lines.len() - 1].iter().map(|l| l.strip_prefix("progress ").unwrap_or_else(|| panic!("{l}")).parse().unwrap()).collect();
    assert!(!progress.is_empty() && progress.windows(2).all(|w| w[0] < w[1]) && *progress.last().unwrap() <= 100, "{progress:?}");
    assert!(err_text(&out).is_empty());
}

#[test]
fn porcelain_failure_is_one_line_without_a_path() {
    let dir = Dir::new("porcelain-fail");
    let out = run_with(&dir.0.join("home"), &["--porcelain"], &dir.0.join("missing.epub"));
    assert_eq!(out.status.code(), Some(1));
    assert_eq!(out_lines(&out), ["failed This file can't be found."]);
}

#[test]
fn no_replace_leaves_the_old_pack() {
    let dir = Dir::new("noreplace");
    let home = dir.0.join("home");
    assert!(run(&home, &epub(&dir.0, &[CHAPTER])).status.success());
    let book = books(&home)[0].join("book.json");
    let before = fs::read(&book).unwrap();
    let out = run_with(&home, &["--porcelain", "--no-replace"], &epub(&dir.0, &[CHAPTER, "<h1>Two</h1><p>More.</p>"]));
    assert_eq!(out.status.code(), Some(3));
    let id = books(&home)[0].file_name().unwrap().to_string_lossy().into_owned();
    assert_eq!(out_lines(&out), [format!("book {id}\tTiny & True"), format!("exists {id}\tTiny & True")]);
    assert_eq!(fs::read(&book).unwrap(), before);
    assert_eq!(names(&home.join("books")), [id]);
}

#[test]
fn source_path_is_saved() {
    let dir = Dir::new("source");
    let home = dir.0.join("home");
    let file = epub(&dir.0, &[CHAPTER]);
    let link = dir.0.join("link.epub");
    std::os::unix::fs::symlink(&file, &link).unwrap();
    assert!(run(&home, &link).status.success());
    let book = fs::read_to_string(books(&home)[0].join("book.json")).unwrap();
    let real = fs::canonicalize(&file).unwrap();
    assert!(book.contains(&format!(r#""source_path":"{}""#, real.display())), "{book}");
}

#[test]
fn the_library_folder_file_is_followed() {
    let dir = Dir::new("libfolder");
    let home = dir.0.join("home");
    fs::create_dir_all(&home).unwrap();
    let shelf = dir.0.join("shelf");
    fs::create_dir_all(&shelf).unwrap();
    fs::write(home.join("library-folder"), format!("{}\n", shelf.display())).unwrap();
    assert!(run(&home, &epub(&dir.0, &[CHAPTER])).status.success());
    assert_eq!(names(&shelf).len(), 1);
    assert!(!home.join("books").exists());
    // Blank means the default.
    fs::write(home.join("library-folder"), "  \n").unwrap();
    assert!(run(&home, &epub(&dir.0, &[CHAPTER])).status.success());
    assert_eq!(names(&home.join("books")).len(), 1);
}

#[test]
fn a_missing_library_folder_is_not_recreated() {
    let dir = Dir::new("gone");
    let home = dir.0.join("home");
    let gone = dir.0.join("unplugged");
    fs::create_dir_all(&home).unwrap();
    fs::write(home.join("library-folder"), gone.to_str().unwrap()).unwrap();
    let out = run(&home, &epub(&dir.0, &["<h1>One</h1><p>Hi.</p>"]));
    assert_eq!(out.status.code(), Some(1));
    assert!(err_text(&out).contains("Can't find the library folder"), "{}", err_text(&out));
    assert!(!gone.exists());
}

#[test]
fn books_flag_wins() {
    let dir = Dir::new("booksflag");
    let home = dir.0.join("home");
    fs::create_dir_all(&home).unwrap();
    fs::write(home.join("library-folder"), dir.0.join("shelf").display().to_string()).unwrap();
    let flag = dir.0.join("flag");
    let out = run_with(&home, &["--books", flag.to_str().unwrap()], &epub(&dir.0, &[CHAPTER]));
    assert!(out.status.success(), "{}", err_text(&out));
    assert_eq!(names(&flag).len(), 1);
    assert!(!dir.0.join("shelf").exists());
}

/// Import `spec` and return the size of the cover, if any.
fn cover_of(name: &str, spec: &Spec, chapters: &[&str]) -> Option<(u32, u32)> {
    let dir = Dir::new(name);
    let home = dir.0.join("home");
    let out = run(&home, &spec.build(&dir.0, chapters));
    assert!(out.status.success(), "{}", err_text(&out));
    let cover = books(&home)[0].join("cover.jpg");
    cover.exists().then(|| size(&cover))
}

fn pic(w: u32, h: u32) -> Vec<u8> {
    let dir = Dir::new(&format!("pic{w}x{h}"));
    picture(&dir.0, w, h, "jpeg")
}

#[test]
fn covers_come_from_metadata() {
    let decoys = || vec![("OPS/z1.jpg", pic(210, 310)), ("OPS/z2.jpg", pic(220, 330))];
    let item = |id: &str, href: &str| format!(r#"<item id="{id}" href="{href}" media-type="image/jpeg"/>"#);
    let first_in_chapter = "<h1>One</h1><p>Hi there.</p><img src=\"z1.jpg\"/>";

    let mut files = decoys();
    files.push(("OPS/a.jpg", pic(200, 300)));
    let manifest = format!(r#"{}<item id="a" href="a.jpg" media-type="image/jpeg" properties="x cover-image"/>"#, item("z", "z2.jpg"));
    let spec = Spec { manifest: &manifest, files, ..Spec::default() };
    assert_eq!(cover_of("cover-prop", &spec, &[first_in_chapter]), Some((200, 300)));

    let mut files = decoys();
    files.push(("OPS/b.jpg", pic(201, 301)));
    let manifest = item("cv", "b.jpg") + &item("z", "z2.jpg");
    let spec = Spec { metadata: r#"<meta name="cover" content="cv"/>"#, manifest: &manifest, files, ..Spec::default() };
    assert_eq!(cover_of("cover-meta", &spec, &[first_in_chapter]), Some((201, 301)));

    let mut files = decoys();
    files.push(("OPS/c.jpg", pic(202, 302)));
    let spec = Spec { guide: r##"<reference type="cover" title="Cover" href="c.jpg#top"/>"##, files, ..Spec::default() };
    assert_eq!(cover_of("cover-ref-image", &spec, &[first_in_chapter]), Some((202, 302)));

    let mut files = decoys();
    files.push(("OPS/d.jpg", pic(203, 303)));
    files.push(("OPS/cover.xhtml", br#"<html><body><div><img alt="x" src="d.jpg"/></div></body></html>"#.to_vec()));
    let spec = Spec { guide: r#"<reference type="cover" href="cover.xhtml"/>"#, files, ..Spec::default() };
    assert_eq!(cover_of("cover-ref-page", &spec, &[first_in_chapter]), Some((203, 303)));

    let mut files = decoys();
    files.push(("OPS/e.jpg", pic(204, 304)));
    files.push(("OPS/cover.xhtml", br#"<html><body><svg xmlns:xlink="http://www.w3.org/1999/xlink"><image width="9" xlink:href="e.jpg"/></svg></body></html>"#.to_vec()));
    let spec = Spec { guide: r#"<reference type="cover" href="cover.xhtml"/>"#, files, ..Spec::default() };
    assert_eq!(cover_of("cover-ref-svg", &spec, &[first_in_chapter]), Some((204, 304)));

    // No metadata: the first picture in reading order that is big enough.
    let files = vec![("OPS/tiny.jpg", pic(100, 100)), ("OPS/f.jpg", pic(205, 305)), ("OPS/g.jpg", pic(206, 306))];
    let ch0 = "<h1>One</h1><p>Hi.</p><img src=\"tiny.jpg\"/>";
    let ch1 = "<h1>Two</h1><p>Hi.</p><img src=\"f.jpg\"/><img src=\"g.jpg\"/>";
    let spec = Spec { files, ..Spec::default() };
    assert_eq!(cover_of("cover-first", &spec, &[ch0, ch1]), Some((205, 305)));

    // No pictures at all: still imports.
    assert_eq!(cover_of("cover-none", &Spec::default(), &[CHAPTER]), None);
    // Only a small one: no cover.
    let spec = Spec { files: vec![("OPS/tiny.jpg", pic(100, 100))], ..Spec::default() };
    assert_eq!(cover_of("cover-small", &spec, &[ch0]), None);
}

#[test]
fn covers_are_scaled_down_never_up() {
    let spec = Spec { manifest: r#"<item id="a" href="a.jpg" properties="cover-image"/>"#, files: vec![("OPS/a.jpg", pic(1200, 1800))], ..Spec::default() };
    assert_eq!(cover_of("scale-down", &spec, &[CHAPTER]), Some((400, 600)));
    let spec = Spec { manifest: r#"<item id="a" href="a.jpg" properties="cover-image"/>"#, files: vec![("OPS/a.jpg", pic(200, 300))], ..Spec::default() };
    assert_eq!(cover_of("scale-keep", &spec, &[CHAPTER]), Some((200, 300)));
}

#[test]
fn a_broken_cover_is_skipped_for_the_next() {
    let spec = Spec {
        metadata: r#"<meta name="cover" content="junk"/>"#,
        manifest: r#"<item id="a" href="gone.jpg" properties="cover-image"/><item id="junk" href="junk.jpg"/>"#,
        guide: r#"<reference type="cover" href="good.jpg"/>"#,
        files: vec![("OPS/junk.jpg", b"this is not a picture".to_vec()), ("OPS/good.jpg", pic(200, 300))],
        ..Spec::default()
    };
    assert_eq!(cover_of("cover-broken", &spec, &[CHAPTER]), Some((200, 300)));
}

#[test]
fn cover_names_with_brackets_and_spaces() {
    let spec = Spec {
        manifest: r#"<item id="a" href="cover%20[1]%20a%20b.jpg" properties="cover-image"/>"#,
        files: vec![("OPS/cover [1] a b.jpg", pic(207, 307)), ("OPS/cover 1 a b.jpg", pic(150, 150))],
        ..Spec::default()
    };
    assert_eq!(cover_of("cover-names", &spec, &[CHAPTER]), Some((207, 307)));
}

/// Import `file` into a fresh home and check the failure message and the clean-up.
fn fails_with(name: &str, make: impl FnOnce(&Path) -> PathBuf, message: &str) {
    let dir = Dir::new(name);
    let home = dir.0.join("home");
    let file = make(&dir.0);
    let out = run(&home, &file);
    let shown = file.file_name().unwrap().to_string_lossy().into_owned();
    assert_eq!(out.status.code(), Some(1), "{name}: {}", err_text(&out));
    assert_eq!(err_text(&out), format!("error: {shown}: {message}\n"), "{name}");
    assert_eq!(names(&home.join("books")), Vec::<String>::new(), "{name}");
    let left: Vec<String> = names(&dir.0.join("tmp")).into_iter().filter(|n| n.starts_with("asteria-")).collect();
    assert!(left.is_empty(), "{name}: {left:?}");
}

#[test]
fn bad_files_say_why() {
    let write = |name: &'static str, bytes: &'static [u8]| move |d: &Path| {
        let f = d.join(name);
        fs::write(&f, bytes).unwrap();
        f
    };
    fails_with("empty", write("e.epub", b""), "This file is empty.");
    fails_with("text", write("t.epub", b"just some words"), "This isn't an EPUB.");
    fails_with("missing", |d| d.join("nope.epub"), "This file can't be found.");
    fails_with("nocontainer", |d| {
        let src = d.join("zz");
        fs::create_dir_all(&src).unwrap();
        fs::write(src.join("a.txt"), "hello").unwrap();
        let f = d.join("n.epub");
        assert!(Command::new("/usr/bin/zip").current_dir(&src).arg("-qr").arg(&f).arg(".").status().unwrap().success());
        f
    }, "This isn't an EPUB.");
    fails_with("truncated", |d| {
        let bytes = fs::read(epub(d, &[CHAPTER])).unwrap();
        let f = d.join("cut.epub");
        fs::write(&f, &bytes[..bytes.len() / 2]).unwrap();
        f
    }, "This file is damaged.");
    fails_with("corrupt", |d| {
        let f = Spec { stored: true, ..Spec::default() }.build(d, &["<h1>One</h1><p>Hi there UNIQUEWORD.</p>"]);
        let mut bytes = fs::read(&f).unwrap();
        let at = bytes.windows(10).position(|w| w == b"UNIQUEWORD").unwrap();
        bytes[at] = b'X';
        fs::write(&f, bytes).unwrap();
        f
    }, "This file is damaged.");
    fails_with("nochapters", |d| epub(d, &["<h1>Cover</h1>"]), "This book has no readable chapters.");

    let drm = "This book is copy-protected (DRM), so it can't be imported.";
    let enc = |algo: &'static str, uri: &'static str| move |d: &Path| {
        let xml = format!(r#"<encryption><EncryptedData><EncryptionMethod Algorithm="{algo}"/><CipherData><CipherReference URI="{uri}"/></CipherData></EncryptedData></encryption>"#);
        Spec { files: vec![("META-INF/encryption.xml", xml.into_bytes())], ..Spec::default() }.build(d, &[CHAPTER])
    };
    fails_with("drm-chapter", enc("http://www.w3.org/2001/04/xmlenc#aes128-cbc", "OPS/ch%200.xhtml"), drm);
    fails_with("drm-rights", |d| Spec { files: vec![("META-INF/rights.xml", b"<rights/>".to_vec())], ..Spec::default() }.build(d, &[CHAPTER]), drm);
    fails_with("drm-sinf", |d| Spec { files: vec![("META-INF/sinf.xml", b"<sinf/>".to_vec())], ..Spec::default() }.build(d, &[CHAPTER]), drm);
}

#[test]
fn a_read_only_library_says_so() {
    use std::os::unix::fs::PermissionsExt;
    let dir = Dir::new("readonly");
    let home = dir.0.join("home");
    fs::create_dir_all(home.join("books")).unwrap();
    fs::set_permissions(home.join("books"), fs::Permissions::from_mode(0o555)).unwrap();
    let out = run(&home, &epub(&dir.0, &[CHAPTER]));
    let after = (names(&home.join("books")), names(&dir.0.join("tmp")).into_iter().filter(|n| n.starts_with("asteria-")).count());
    fs::set_permissions(home.join("books"), fs::Permissions::from_mode(0o755)).unwrap();
    assert_eq!(out.status.code(), Some(1));
    assert!(err_text(&out).ends_with(": The library folder can't be written to: Permission denied.\n"), "{}", err_text(&out));
    assert_eq!(after, (vec![], 0));
}

#[test]
fn font_obfuscation_is_not_drm() {
    let cases = [
        ("http://www.idpf.org/2008/embedding", "OPS/f.bin"),
        ("http://ns.adobe.com/pdf/enc#RC", "OPS/f.bin"),
        ("http://example.com/whatever", "OPS/fonts/a.otf"),
    ];
    for (i, (algo, uri)) in cases.into_iter().enumerate() {
        let dir = Dir::new(&format!("fonts{i}"));
        let xml = format!(r#"<encryption><EncryptedData><EncryptionMethod Algorithm="{algo}"/><CipherData><CipherReference URI="{uri}"/></CipherData></EncryptedData></encryption>"#);
        let file = Spec { files: vec![("META-INF/encryption.xml", xml.into_bytes())], ..Spec::default() }.build(&dir.0, &[CHAPTER]);
        let out = run(&dir.0.join("home"), &file);
        assert!(out.status.success(), "{algo}: {}", err_text(&out));
    }
}

#[test]
fn tidy_removes_leftovers_of_dead_imports() {
    let dir = Dir::new("tidy");
    let home = dir.0.join("home");
    let shelf = home.join("books");
    let tmp = dir.0.join("tmp");
    let (dead, live) = (dead_pid(), std::process::id());
    for name in [
        format!(".a.{dead}.new"), format!(".b.{dead}.old"), "b".into(), format!(".c.{dead}.old"),
        format!(".d.{live}.new"), format!(".e.{live}.old"),
    ] {
        fs::create_dir_all(shelf.join(&name)).unwrap();
        fs::write(shelf.join(&name).join("book.json"), name.as_bytes()).unwrap();
    }
    for name in [format!("asteria-{dead}-1"), format!("asteria-{live}-2"), "asteria-test-x-1".to_string()] {
        fs::create_dir_all(tmp.join(name)).unwrap();
    }
    let out = command(&home).args(["tidy", "--books"]).arg(&shelf).output().unwrap();
    assert!(out.status.success(), "{}", err_text(&out));
    assert_eq!(names(&shelf), [format!(".d.{live}.new"), format!(".e.{live}.old"), "b".to_string(), "c".into()]);
    assert_eq!(fs::read_to_string(shelf.join("c/book.json")).unwrap(), format!(".c.{dead}.old"));
    assert_eq!(names(&tmp), [format!("asteria-{live}-2"), "asteria-test-x-1".into()]);

    // Every import tidies first.
    fs::create_dir_all(shelf.join(format!(".z.{dead}.new"))).unwrap();
    assert!(run(&home, &epub(&dir.0, &[CHAPTER])).status.success());
    assert!(!shelf.join(format!(".z.{dead}.new")).exists());
}

#[test]
fn a_name_with_brackets_opens_that_file_not_its_neighbour() {
    let dir = Dir::new("brackets-in-name");
    // unzip reads "[1]" in the zip's own path as "1".
    let neighbour = epub(&dir.0, &["<p>The neighbour walks home.</p>"]);
    fs::rename(neighbour, dir.0.join("Book 1.epub")).unwrap();
    let wanted = epub(&dir.0, &["<p>The wanted book sails away.</p>"]);
    let file = dir.0.join("Book [1].epub");
    fs::rename(wanted, &file).unwrap();
    let before = fs::read(&file).unwrap();
    let out = run(&dir.0, &file);
    assert!(out.status.success(), "{}", err_text(&out));
    let chapter = fs::read_to_string(books(&dir.0)[0].join("chapters/0000.json")).unwrap();
    assert!(chapter.contains("sails") && !chapter.contains("neighbour"), "{chapter}");
    let info = fs::read_to_string(books(&dir.0)[0].join("book.json")).unwrap();
    assert!(info.contains("Book [1].epub"), "the real file is the source, not the link: {info}");
    assert_eq!(fs::read(&file).unwrap(), before);
}

#[test]
fn a_missing_library_folder_is_said_in_porcelain() {
    let dir = Dir::new("porcelain-missing");
    let file = epub(&dir.0, &["<p>One.</p>"]);
    fs::write(dir.0.join("library-folder"), "/nowhere/at/all").unwrap();
    let out = run_with(&dir.0, &["--porcelain"], &file);
    assert_eq!(out.status.code(), Some(1));
    assert_eq!(out_lines(&out), ["failed Can't find the library folder /nowhere/at/all."]);
}

// Damaged, oversized and odd files.

fn refused(out: &Output, why: &str) {
    assert_eq!(out.status.code(), Some(1), "{}{}", String::from_utf8_lossy(&out.stdout), err_text(out));
    assert!(err_text(out).contains(why), "{}", err_text(out));
}

/// Where `name`'s entry starts, in the list at the end of the zip or (`local`) beside its data.
fn header(zip: &[u8], name: &str, local: bool) -> usize {
    let (mark, size) = if local { (b"PK\x03\x04", 30) } else { (b"PK\x01\x02", 46) };
    (0..zip.len()).find(|&i| zip[i..].starts_with(mark) && zip[i + size..].starts_with(name.as_bytes())).unwrap()
}

#[test]
fn a_chapter_that_unpacks_to_nothing_is_damage() {
    let dir = Dir::new("lostchapter");
    let file = epub(&dir.0, &["<h1>One</h1><p>Hi there.</p>", "<h1>Two</h1><p>Gone.</p>", "<h1>Three</h1><p>Bye now.</p>"]);
    let mut zip = fs::read(&file).unwrap();
    // `unzip` leaves an empty file for a compression it doesn't know, and only warns.
    let at = header(&zip, "OPS/ch 1.xhtml", true) + 8;
    zip[at] = 99;
    fs::write(&file, zip).unwrap();
    let home = dir.0.join("home");
    refused(&run(&home, &file), "This file is damaged.");
    assert!(books(&home).is_empty());
}

const TOO_BIG: usize = 201 << 20;

#[test]
fn a_book_with_too_much_text_is_refused() {
    let dir = Dir::new("toobig");
    let file = Spec { files: vec![("OPS/big.xml", vec![b' '; TOO_BIG])], ..Spec::default() }.build(&dir.0, &[CHAPTER]);
    refused(&run(&dir.0.join("home"), &file), "This book is too big to import.");
    // One that lies about its size is caught once it's unpacked.
    let mut zip = fs::read(&file).unwrap();
    let at = header(&zip, "OPS/big.xml", false) + 24;
    zip[at..at + 4].copy_from_slice(&9u32.to_le_bytes());
    fs::write(&file, zip).unwrap();
    assert_eq!(run(&dir.0.join("home"), &file).status.code(), Some(1));
    assert!(books(&dir.0.join("home")).is_empty());
    assert!(names(&dir.0.join("tmp")).is_empty());
}

#[test]
fn a_book_that_lies_about_its_size_is_stopped_early() {
    let dir = Dir::new("liar");
    epub(&dir.0, &[CHAPTER]);
    // A file with a hole in it: 1 GB of zeros that take no room here.
    fs::File::create(dir.0.join("src/OPS/big.xml")).unwrap().set_len(1024 << 20).unwrap();
    let file = rezip(&dir.0);
    let mut zip = fs::read(&file).unwrap();
    let at = header(&zip, "OPS/big.xml", false) + 24;
    zip[at..at + 4].copy_from_slice(&9u32.to_le_bytes());
    fs::write(&file, zip).unwrap();
    let (out, most, _) = import_watching(&dir.0.join("home"), &file, &dir.0.join("tmp"));
    refused(&out, "This book is too big to import.");
    assert!(most < 600 << 20, "a file of {most} bytes was written");
    assert!(names(&dir.0.join("tmp")).is_empty());
}

#[test]
fn pictures_dont_count_towards_the_size() {
    let dir = Dir::new("bigpictures");
    let file = Spec { files: vec![("OPS/big.jpg", vec![0; TOO_BIG])], ..Spec::default() }.build(&dir.0, &[CHAPTER]);
    let out = run(&dir.0.join("home"), &file);
    assert!(out.status.success(), "{}", err_text(&out));
}

#[test]
fn a_book_with_links_in_it_is_refused() {
    let dir = Dir::new("links");
    let file = epub(&dir.0, &[CHAPTER]);
    let page = dir.0.join("src/OPS/ch 0.xhtml");
    fs::remove_file(&page).unwrap();
    // macOS refuses a link that leads outside, so this one stays inside.
    std::os::unix::fs::symlink("book.opf", &page).unwrap();
    assert!(Command::new("/usr/bin/zip").current_dir(dir.0.join("src")).arg("-yq").arg(&file).arg("OPS/ch 0.xhtml").status().unwrap().success());
    refused(&run(&dir.0.join("home"), &file), "This file is damaged.");
}

#[test]
fn utf16_files_are_read() {
    let dir = Dir::new("utf16");
    let home = dir.0.join("home");
    let page = utf16("<html><body><h1>Café</h1><p>Hi there.</p></body></html>");
    let file = Spec { utf16: true, files: vec![("OPS/ch 0.xhtml", page)], ..Spec::default() }.build(&dir.0, &[CHAPTER]);
    let out = run(&home, &file);
    assert!(out.status.success(), "{}", err_text(&out));
    let book = fs::read_to_string(books(&home)[0].join("book.json")).unwrap();
    assert!(book.contains(r#""title":"Tiny & True""#) && book.contains(r#""title":"Café""#), "{book}");
}

#[test]
fn a_utf16_lock_is_still_a_lock() {
    let dir = Dir::new("utf16drm");
    let lock = r#"<encryption><EncryptedData><EncryptionMethod Algorithm="x"/><CipherReference URI="OPS/ch%200.xhtml"/></EncryptedData></encryption>"#;
    let file = Spec { files: vec![("META-INF/encryption.xml", utf16(lock))], ..Spec::default() }.build(&dir.0, &[CHAPTER]);
    refused(&run(&dir.0.join("home"), &file), "copy-protected");
}

#[test]
fn control_characters_never_reach_the_terminal() {
    let dir = Dir::new("control");
    let file = Spec { title: "Red&#27;[31m&#x9b;2J&#7;&#9;title", ..Spec::default() }.build(&dir.0, &["<h1>On&#27;[1me</h1><p>Hi there.</p>"]);
    for flags in [&[][..], &["--porcelain"]] {
        let out = run_with(&dir.0.join("home"), flags, &file);
        assert!(out.status.success(), "{}", err_text(&out));
        for line in out_lines(&out) {
            let text = line.replacen('\t', "", if flags.is_empty() { 0 } else { 1 });
            assert!(!text.chars().any(char::is_control), "{line:?}");
        }
    }
}

#[test]
fn failures_say_why() {
    use std::os::unix::fs::PermissionsExt;
    let dir = Dir::new("why");
    let home = dir.0.join("home");
    let file = epub(&dir.0, &[CHAPTER]);
    fs::create_dir_all(home.join("books")).unwrap();
    let mode = |path: &Path, bits| fs::set_permissions(path, fs::Permissions::from_mode(bits)).unwrap();
    mode(&home.join("books"), 0o500);
    let out = run(&home, &file);
    mode(&home.join("books"), 0o700);
    refused(&out, "The library folder can't be written to: Permission denied.");
    mode(&file, 0);
    refused(&run(&home, &file), "This file can't be opened: Permission denied.");
}

/// Zip `dir/src` again after a test has changed what's in it.
fn rezip(dir: &Path) -> PathBuf {
    let file = dir.join("tiny.epub");
    let _ = fs::remove_file(&file);
    assert!(Command::new("/usr/bin/zip").current_dir(dir.join("src")).arg("-qr").arg(&file).arg(".").status().unwrap().success());
    file
}

/// Every file under a folder, with its size.
fn files_under(dir: &Path, out: &mut Vec<(PathBuf, u64)>) {
    for entry in fs::read_dir(dir).into_iter().flatten().flatten() {
        let Ok(meta) = entry.metadata() else { continue };
        if meta.is_dir() {
            files_under(&entry.path(), out);
        } else {
            out.push((entry.path(), meta.len()));
        }
    }
}

#[test]
fn a_chapter_path_cannot_leave_the_book() {
    let dir = Dir::new("escape");
    let home = dir.0.join("home");
    let canary = dir.0.join("canary.xhtml");
    fs::write(&canary, "<html><body><p>CANARY-TEXT-FROM-OUTSIDE</p></body></html>").unwrap();
    epub(&dir.0, &[CHAPTER]);
    let opf = dir.0.join("src/OPS/book.opf");
    // Exactly enough `..` to reach the top: the scratch folder, `asteria-…`, `text` and `OPS` sit below the temp folder.
    let depth = dir.0.join("tmp").components().filter(|c| matches!(c, std::path::Component::Normal(_))).count() + 3;
    let way = format!("{}{}", "../".repeat(depth), canary.to_str().unwrap().trim_start_matches('/'));
    let text = fs::read_to_string(&opf).unwrap().replace("ch%200.xhtml", &way);
    fs::write(&opf, text).unwrap();
    let out = run(&home, &rezip(&dir.0));
    refused(&out, "This file is damaged.");
    let mut found = Vec::new();
    files_under(&home, &mut found);
    for (path, _) in found {
        let bytes = fs::read(&path).unwrap_or_default();
        assert!(!String::from_utf8_lossy(&bytes).contains("CANARY-TEXT"), "leaked into {path:?}");
    }
}

#[test]
fn a_chapter_in_a_sibling_folder_imports() {
    let dir = Dir::new("sibling");
    let home = dir.0.join("home");
    epub(&dir.0, &["<h1>One</h1><p>Sibling words.</p>"]);
    fs::create_dir_all(dir.0.join("src/Text")).unwrap();
    fs::rename(dir.0.join("src/OPS/ch 0.xhtml"), dir.0.join("src/Text/c1.xhtml")).unwrap();
    let opf = dir.0.join("src/OPS/book.opf");
    let text = fs::read_to_string(&opf).unwrap().replace("ch%200.xhtml", "../Text/c1.xhtml");
    fs::write(&opf, text).unwrap();
    let out = run(&home, &rezip(&dir.0));
    assert!(out.status.success(), "{}", err_text(&out));
    assert_eq!(books(&home).len(), 1);
}

/// The biggest file under `watch` while the command runs, and how long it took.
fn import_watching(home: &Path, file: &Path, watch: &Path) -> (Output, u64, std::time::Duration) {
    let started = std::time::Instant::now();
    let child = command(home).arg("import").arg(file).stdout(std::process::Stdio::piped()).stderr(std::process::Stdio::piped()).spawn().unwrap();
    let pid = child.id();
    let watch = watch.to_path_buf();
    let poll = std::thread::spawn(move || {
        let (mut most, mut idle) = (0, false);
        while !idle {
            let mut found = Vec::new();
            files_under(&watch, &mut found);
            most = found.iter().map(|f| f.1).fold(most, u64::max);
            // `kill -0` says whether the command is still there.
            idle = !Command::new("/bin/kill").args(["-0", &pid.to_string()]).output().is_ok_and(|o| o.status.success());
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        most
    });
    let out = child.wait_with_output().unwrap();
    (out, poll.join().unwrap(), started.elapsed())
}

#[test]
fn a_huge_cover_file_is_skipped() {
    let dir = Dir::new("hugecover");
    let home = dir.0.join("home");
    let spec = Spec { manifest: r#"<item id="a" href="a.jpg" properties="cover-image"/>"#, files: vec![("OPS/a.jpg", vec![0; 64 << 20])], ..Spec::default() };
    let file = spec.build(&dir.0, &[CHAPTER]);
    assert!(fs::metadata(&file).unwrap().len() < 5 << 20, "the zip should squash the zeros");
    let (out, most, took) = import_watching(&home, &file, &dir.0.join("tmp"));
    assert!(out.status.success(), "{}", err_text(&out));
    assert_eq!(books(&home).len(), 1);
    assert!(!books(&home)[0].join("cover.jpg").exists());
    assert!(most <= 21 << 20, "a file of {most} bytes was written");
    assert!(took.as_secs() < 10, "took {took:?}");
}

fn crc32(bytes: &[u8]) -> u32 {
    let mut crc = !0u32;
    for &b in bytes {
        crc ^= u32::from(b);
        for _ in 0..8 {
            crc = if crc & 1 == 1 { (crc >> 1) ^ 0xedb8_8320 } else { crc >> 1 };
        }
    }
    !crc
}

/// Deflate's fixed-code blocks, built bit by bit: one zero byte, then copies of it.
fn zeros_deflated(len: u64) -> Vec<u8> {
    struct Bits(Vec<u8>, u32);
    impl Bits {
        fn low_first(&mut self, value: u32, count: u32) {
            for i in 0..count {
                if self.1.is_multiple_of(8) {
                    self.0.push(0);
                }
                *self.0.last_mut().unwrap() |= (((value >> i) & 1) as u8) << (self.1 % 8);
                self.1 += 1;
            }
        }
        fn code(&mut self, value: u32, count: u32) {
            for i in (0..count).rev() {
                self.low_first((value >> i) & 1, 1);
            }
        }
    }
    const BASE: [u32; 28] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227];
    let mut bits = Bits(Vec::new(), 0);
    bits.low_first(1, 1); // last block
    bits.low_first(1, 2); // fixed codes
    bits.code(0x30, 8); // literal 0
    let mut left = len - 1;
    while left > 0 {
        let run = left.min(258) as u32;
        let symbol = if run == 258 { 285 } else { 257 + BASE.iter().rposition(|&b| b <= run).unwrap() as u32 };
        if symbol < 280 { bits.code(symbol - 256, 7) } else { bits.code(0xc0 + symbol - 280, 8) }
        if symbol != 285 {
            let index = (symbol - 257) as usize;
            let extra = if index < 8 { 0 } else { (index as u32 - 4) / 4 };
            bits.low_first(run - BASE[index], extra);
        }
        bits.code(0, 5); // one byte back
        left -= u64::from(run);
    }
    bits.code(0, 7); // end of block
    let mut out = vec![0x78, 0x01];
    out.extend(bits.0);
    out.extend((((len % 65521) as u32) << 16 | 1).to_be_bytes()); // Adler-32 of all zeros
    out
}

/// A valid black-and-white PNG of the given size, written by hand. It is small, but a decoder must build every pixel.
fn big_png(w: u32, h: u32) -> Vec<u8> {
    let chunk = |kind: &[u8; 4], data: &[u8]| {
        let mut c = (data.len() as u32).to_be_bytes().to_vec();
        let body: Vec<u8> = kind.iter().chain(data).copied().collect();
        c.extend(&body);
        c.extend(crc32(&body).to_be_bytes());
        c
    };
    let mut header = [w.to_be_bytes(), h.to_be_bytes()].concat();
    header.extend([1, 0, 0, 0, 0]); // one bit, grey
    let row = u64::from(w).div_ceil(8) + 1;
    let mut png = b"\x89PNG\r\n\x1a\n".to_vec();
    png.extend(chunk(b"IHDR", &header));
    png.extend(chunk(b"IDAT", &zeros_deflated(row * u64::from(h))));
    png.extend(chunk(b"IEND", b""));
    png
}

#[test]
fn a_cover_with_too_many_pixels_is_skipped() {
    let dir = Dir::new("manypixels");
    let home = dir.0.join("home");
    let png = big_png(30000, 30000);
    let loose = dir.0.join("big.png");
    fs::write(&loose, &png).unwrap();
    assert_eq!(size(&loose), (30000, 30000));
    let spec = Spec { manifest: r#"<item id="a" href="a.png" properties="cover-image"/>"#, files: vec![("OPS/a.png", png)], ..Spec::default() };
    let file = spec.build(&dir.0, &[CHAPTER]);
    let started = std::time::Instant::now();
    let out = run(&home, &file);
    assert!(out.status.success(), "{}", err_text(&out));
    assert_eq!(books(&home).len(), 1);
    assert!(!books(&home)[0].join("cover.jpg").exists());
    assert!(started.elapsed().as_secs() < 10, "took {:?}", started.elapsed());
}
