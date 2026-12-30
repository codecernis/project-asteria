use std::rc::Rc;

use asteria_shell::faces::{self, Family, Weight};
use asteria_shell::text::{Paragraphs, Piece};
use asteria_shell::word::Typeface;

fn face() -> Typeface {
    Typeface::new(faces::bundled(Family::Serif, Weight::Regular), Rc::default())
}

fn plain(text: &str) -> Vec<Piece> {
    vec![Piece { text: text.into(), ink: 0xFFFFFF, behind: None }]
}

#[test]
fn text_wraps_and_grows_down() {
    let face = face();
    let tall = |text: &str, width: f32| Paragraphs::new(&face, &plain(text), 15.0, width, 5.0).height;
    let one = tall("one", 400.0);
    let line = face.line(15.0).1 + 5.0;
    assert!((tall("one\n\ntwo", 400.0) - (one + 2.0 * line)).abs() < 0.01);
    let long = "word ".repeat(100);
    assert!(tall(&long, 200.0) > tall(&long, 400.0) * 1.6);
    // A word wider than the page takes the lines it needs, as in the Swift app, and nothing hangs.
    let lines = Paragraphs::new(&face, &plain(&format!("a {} b", "m".repeat(60))), 15.0, 100.0, 5.0).lines() as f32;
    assert!(lines >= (face.width("m", 15.0) * 60.0 / 100.0).ceil(), "{lines} lines");
}

#[test]
fn a_word_split_by_colour_stays_together() {
    let face = face();
    let two = |a: &str, b: &str| vec![Piece { text: a.into(), ink: 1, behind: None }, Piece { text: b.into(), ink: 2, behind: Some((3, 80)) }];
    let wide = face.width("aaaa bbbb", 15.0);
    let height = |pieces: &[Piece]| Paragraphs::new(&face, pieces, 15.0, wide + 2.0, 0.0).height;
    assert_eq!(height(&two("aaaa bb", "bb")), face.line(15.0).1);
    assert_eq!(height(&two("aaaa bbb", "bbb")), 2.0 * face.line(15.0).1);
}

#[test]
fn it_draws_ink_and_the_mark_behind() {
    let face = face();
    let pieces = [Piece { text: "one ".into(), ink: 0x00FF00, behind: None }, Piece { text: "two".into(), ink: 0xFFFFFF, behind: Some((0xFF0000, 77)) }];
    let picture = Paragraphs::new(&face, &pieces, 15.0, 100.0, 0.0).draw(2.0).unwrap();
    assert_eq!(picture.width, 200);
    let has = |f: &dyn Fn(&[u8]) -> bool| picture.pixels.chunks(4).any(f);
    assert!(has(&|p| p == [0, 255, 0, 255]) && has(&|p| p == [77, 0, 0, 77]) && has(&|p| p[0] == 255 && p[1] > 200 && p[3] == 255));
    assert!(Paragraphs::new(&face, &[], 15.0, 100.0, 0.0).draw(1.0).is_some_and(|p| p.pixels.iter().all(|&b| b == 0)));
}

#[test]
fn long_text_is_cut_with_dots() {
    let face = face();
    let long = "The Extraordinary Beyonder Pathways of a Forgotten Age and Other Stories";
    let page = Paragraphs::new(&face, &plain(long), 14.0, 150.0, 0.0);
    assert!(page.lines() > 2);
    let cut = page.at_most(&face, 2);
    assert_eq!((cut.lines(), cut.height), (2, 2.0 * face.line(14.0).1));
    assert!(!cut.spills());
    let short = Paragraphs::new(&face, &plain("One"), 14.0, 150.0, 0.0).at_most(&face, 2);
    assert_eq!(short.lines(), 1);
}

#[test]
fn centred_lines_are_in_the_middle() {
    let face = face();
    let picture = Paragraphs::new(&face, &plain("one\ntwelve"), 20.0, 200.0, 0.0).centred().draw(1.0).unwrap();
    let half = picture.height as usize / 2;
    for rows in [0..half, half..picture.height as usize] {
        let inked = |x: usize| rows.clone().any(|y| picture.pixels[(y * 200 + x) * 4 + 3] > 100);
        let (first, last) = ((0..200).find(|&x| inked(x)).unwrap(), (0..200).rfind(|&x| inked(x)).unwrap());
        assert!((first + last).abs_diff(200) <= 4, "{first} {last}");
    }
}

#[test]
fn a_word_wider_than_the_page_is_broken_to_fit() {
    let word = "虎".repeat(160);
    let page = Paragraphs::new(&face(), &plain(&format!("Look: {word} there")), 15.0, 300.0, 5.0);
    let once = Paragraphs::new(&face(), &plain("Look: there"), 15.0, 300.0, 5.0);
    assert!(page.spills() && !once.spills());
    assert!(page.lines() > 5, "{} lines", page.lines());
    let picture = page.draw(1.0).unwrap();
    // Whatever's on the last line is there because the lines before it are full, not cut.
    let inked = |y: std::ops::Range<u32>| y.flat_map(|y| (0..picture.width).map(move |x| (y * picture.width + x) as usize * 4 + 3)).filter(|&i| picture.pixels[i] > 0).count();
    assert!(inked(picture.height * 2 / 3..picture.height) > 100);
}

#[test]
fn a_novel_long_word_costs_little() {
    let began = std::time::Instant::now();
    Paragraphs::new(&face(), &plain(&"a".repeat(900_000)), 15.0, 300.0, 5.0);
    assert!(began.elapsed().as_secs_f64() < 2.0, "{:?}", began.elapsed());
}
