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

/// Carries on from the last word looked at.
async fn holds(app: &Rc<App>, count: usize) -> bool {
    let place = app.screen.borrow().colours.place;
    let page = app.screen.borrow().colours.page;
    let (mut seen, mut furthest, mut worst) = (0, 0.0f32, String::new());
    while seen < count {
        let token = {
            let mut model = app.model.borrow_mut();
            let Some(reader) = &mut model.reader else { return false };
            let next = reader.index() + 1;
            if next >= reader.chapter().tokens.len() {
                reader.jump_chapter(1, 0.0);
            } else {
                reader.jump(next as isize);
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
        let (x, y, reach) = (to.get_anchor_x(), to.get_centre_y(), to.get_reach());
        // The minimap's own mark is red too.
        let across = if app.model.borrow().minimap_visible { crate::map::WIDTH as f32 } else { 0.0 };
        let across = shot.width() as usize - (across * density) as usize;
        let Some(centre) = red_centre(&shot, place, page, density, across, (y - reach + 13.0, y + reach - 13.0)) else {
            println!("  no red letter in {}", token.text);
            return false;
        };
        let off = (centre - x).abs();
        if off > furthest {
            (furthest, worst) = (off, token.text.clone());
        }
        seen += 1;
        if seen % 50 == 0 {
            wait(0.0).await;
        }
    }
    let settings = app.model.borrow().settings().clone();
    let density = app.ui.window().scale_factor();
    println!("{seen} words through the window, {:?} at {}, {density} pixels to a point: furthest {furthest:.3} pt ({worst})", settings.font, settings.text_scale);
    furthest < 0.1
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
