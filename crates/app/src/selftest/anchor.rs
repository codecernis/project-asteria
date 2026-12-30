//! Shows words through the real window and finds the red letter in what came out: `--words` of them in every typeface, or in
//! `--font`, at three sizes.

use std::rc::Rc;

use asteria_core::{ReadingFont, Tag};
use slint::ComponentHandle;

use super::{number, open_book, value, wait};
use crate::app::App;
use crate::ui::Reading;

pub async fn run(app: &Rc<App>) -> bool {
    if !open_book(app) {
        return false;
    }
    let fonts = value("--font").map_or(ReadingFont::ALL.to_vec(), |name| {
        ReadingFont::ALL.into_iter().filter(|f| format!("{f:?}").eq_ignore_ascii_case(&name)).collect()
    });
    let words = number("--words", 60.0) as usize;
    let mut ok = !fonts.is_empty();
    for font in fonts {
        for (scale, minimap) in [(1.0, true), (0.6, false), (1.6, true)] {
            {
                let mut model = app.model.borrow_mut();
                if model.minimap_visible != minimap {
                    model.toggle_minimap();
                }
                model.change(|s| (s.font, s.text_scale) = (font, scale));
            }
            app.refresh();
            wait(0.4).await;
            ok &= holds(app, words).await;
        }
    }
    ok
}

/// From the start of the book, each time.
async fn holds(app: &Rc<App>, count: usize) -> bool {
    let place = app.screen.borrow().colours.place;
    let page = app.screen.borrow().colours.page;
    if let Some(reader) = &mut app.model.borrow_mut().reader {
        reader.go_to_chapter(0);
    }
    let mut different = std::collections::HashSet::new();
    let (mut seen, mut furthest, mut roughly, mut worst) = (0, 0.0f32, 0.0f32, String::new());
    while seen < count {
        let token = {
            let mut model = app.model.borrow_mut();
            let Some(reader) = &mut model.reader else { return false };
            let was = (reader.chapter_index(), reader.index());
            // A jump to a pause lands on the word before it, which would be the same word for ever.
            let next = (was.1 + 1..reader.chapter().tokens.len()).find(|&i| reader.chapter().tokens[i].tag != Tag::Pause);
            match next {
                Some(next) => reader.jump(next as isize),
                None => reader.go_to_chapter(was.0 + 1),
            }
            if (reader.chapter_index(), reader.index()) <= was {
                println!("  stuck after {seen} words");
                return false;
            }
            reader.token().clone()
        };
        if matches!(token.tag, Tag::Card | Tag::Pause) || !token.text[token.anchor_range()].chars().any(char::is_alphanumeric) {
            continue;
        }
        app.refresh();
        let shot = match app.ui.window().take_snapshot() {
            Ok(shot) => shot,
            Err(error) => {
                println!("  no picture of the window: {error}");
                return false;
            }
        };
        let to = app.ui.global::<Reading>();
        let density = app.ui.window().scale_factor();
        let measured = untouched(&shot, &to, page, density).and_then(|()| true_place(app, &token, &to, density));
        let off = match measured {
            Ok(off) => off,
            Err(why) => {
                println!("  {}: {why}", token.text);
                return false;
            }
        };
        let (x, y, reach) = (to.get_anchor_x(), to.get_centre_y(), to.get_reach());
        // The minimap's own mark is red too.
        let across = if app.model.borrow().minimap_visible { crate::map::WIDTH as f32 } else { 0.0 };
        let across = shot.width() as usize - (across * density) as usize;
        let Some(centre) = red_centre(&shot, place, page, density, across, (y - reach + 13.0, y + reach - 13.0)) else {
            println!("  no red letter in {}", token.text);
            return false;
        };
        roughly = roughly.max((centre - x).abs());
        if off > furthest {
            (furthest, worst) = (off, token.text.clone());
        }
        different.insert(token.text.clone());
        seen += 1;
        if seen % 50 == 0 {
            wait(0.0).await;
        }
    }
    let settings = app.model.borrow().settings().clone();
    let density = app.ui.window().scale_factor();
    println!("{seen} words through the window, {} different, {:?} at {}, {density} pixels to a point: furthest {furthest:.3} pt ({worst}); read off the screen's own blurred edges, {roughly:.3}", different.len(), settings.font, settings.text_scale);
    furthest < 0.1
}

/// How far the letter is from its place, the worse of two ways. Its real middle, from the same word drawn eight times finer, as
/// blurred edges on a screen can't say to a tenth of a point; and how far the screen's pixels move its balance point from there.
fn true_place(app: &Rc<App>, token: &asteria_core::Token, to: &Reading, density: f32) -> Result<f32, String> {
    const FINE: f32 = 8.0;
    let screen = app.screen.borrow();
    let (Some(real), Some(fine)) = (screen.redrawn(token, density), screen.redrawn(token, FINE)) else { return Err("it isn't drawn".into()) };
    let shown = to.get_word().to_rgba8_premultiplied().ok_or("the word has no picture")?;
    let same = (shown.width(), shown.height()) == (real.width, real.height)
        && shown.as_slice().iter().zip(real.pixels.chunks_exact(4)).all(|(a, b)| a.a.abs_diff(b[3]) <= 1);
    if !same {
        return Err("what's shown isn't the shape that was measured".into());
    }
    let corner = (to.get_word_x() * density, to.get_word_y() * density);
    if (corner.0 - real.left as f32).abs() > 0.01 || (corner.1 - real.top as f32).abs() > 0.01 {
        return Err(format!("it's shown at {corner:?}, not {:?}", (real.left, real.top)));
    }
    let (edges, truth) = middles(&fine).ok_or("no red when drawn finely")?;
    let (_, balance) = middles(&real).ok_or("no red in its picture")?;
    Ok((edges / FINE - to.get_anchor_x()).abs().max((balance / density - truth / FINE).abs()))
}

/// The red letter's middle in pixels from the window's left: halfway between its edges, and where it would balance.
fn middles(p: &asteria_shell::word::Picture) -> Option<(f32, f32)> {
    let red = |x: u32| (0..p.height).map(|y| f64::from(p.pixels[((y * p.width + x) * 4) as usize])).sum::<f64>();
    let columns: Vec<(f64, f64)> = (0..p.width).map(|x| (f64::from(p.left) + f64::from(x) + 0.5, red(x))).filter(|c| c.1 > 0.0).collect();
    let (sum, all) = columns.iter().fold((0.0, 0.0), |(s, a), (x, n)| (s + x * n, a + n));
    Some((((columns.first()?.0 + columns.last()?.0) / 2.0) as f32, (sum / all) as f32))
}

/// Whether the window shows the very pixels the word was drawn with, in the place it was drawn for.
fn untouched(shot: &slint::SharedPixelBuffer<slint::Rgba8Pixel>, to: &Reading, page: u32, density: f32) -> Result<(), String> {
    let Some(word) = to.get_word().to_rgba8_premultiplied() else { return Err("the word has no picture".into()) };
    let (left, top) = (to.get_word_x() * density, to.get_word_y() * density);
    if (left - left.round()).abs() > 0.001 || (top - top.round()).abs() > 0.001 {
        return Err(format!("it's at {left}, {top}, between pixels"));
    }
    let (left, top) = (left.round() as i64, top.round() as i64);
    let mut worst = 0;
    for (i, p) in word.as_slice().iter().enumerate() {
        let (x, y) = (left + i64::from(i as u32 % word.width()), top + i64::from(i as u32 / word.width()));
        // Where there's no ink, what's behind shows.
        if p.a == 0 || x < 0 || y < 0 || x >= i64::from(shot.width()) || y >= i64::from(shot.height()) {
            continue;
        }
        let there = shot.as_slice()[(y * i64::from(shot.width()) + x) as usize];
        for (ink, there, shift) in [(p.r, there.r, 16), (p.g, there.g, 8), (p.b, there.b, 0)] {
            let behind = (page >> shift & 0xFF) * (255 - u32::from(p.a));
            worst = worst.max((i32::from(ink) + ((behind + 127) / 255) as i32 - i32::from(there)).abs());
        }
    }
    if worst > 2 { Err(format!("a pixel differs from the drawing by {worst} of 255")) } else { Ok(()) }
}

/// The middle of the red ink, in points. Its edges are part covered pixels, so how red the first and last columns get
/// says how far into them the letter goes.
fn red_centre(shot: &slint::SharedPixelBuffer<slint::Rgba8Pixel>, place: u32, page: u32, density: f32, across: usize, rows: (f32, f32)) -> Option<f32> {
    let part = |hex: u32, shift: u32| (hex >> shift & 0xFF) as f32;
    // Along the line from the page's colour to the red one, and not off to one side of it as the other ink is.
    let way = [16, 8, 0].map(|s| part(place, s) - part(page, s));
    let long: f32 = way.iter().map(|w| w * w).sum();
    let wide = shot.width() as usize;
    let mut columns = vec![0.0f32; wide];
    let first = (rows.0 * density).max(0.0) as usize;
    for (i, p) in shot.as_slice()[first * wide..((rows.1 * density) as usize).min(shot.height() as usize) * wide].iter().enumerate() {
        let from = [f32::from(p.r) - part(page, 16), f32::from(p.g) - part(page, 8), f32::from(p.b) - part(page, 0)];
        let along = from.iter().zip(way).map(|(a, b)| a * b).sum::<f32>() / long;
        let aside: f32 = from.iter().zip(way).map(|(a, b)| (a - b * along).powi(2)).sum::<f32>().sqrt();
        if along > 0.02 && aside < 12.0 && i % wide < across {
            columns[i % wide] = columns[i % wide].max(along.min(1.0));
        }
    }
    let (first, last) = (columns.iter().position(|&c| c > 0.5)?, columns.iter().rposition(|&c| c > 0.5)?);
    let edge = |i: Option<usize>| i.and_then(|i| columns.get(i)).copied().unwrap_or(0.0);
    let left = first as f32 + (1.0 - columns[first]) - edge(first.checked_sub(1));
    let right = last as f32 + columns[last] + edge(Some(last + 1));
    Some((left + right) / 2.0 / density)
}
