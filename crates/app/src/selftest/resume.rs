//! `--phase read` reads and quits; `check` reopens and says where it is; `run` reads until it's killed; `lost` says how
//! much reading a kill cost. The script compares them.

use std::io::Write;
use std::rc::Rc;

use asteria_core::Reader;

use super::harness::*;
use super::{until, value, wait};
use crate::app::App;
use crate::model::Changed;

fn say(reader: &Reader) -> String {
    format!("{}:{} {}", reader.chapter_index(), reader.index(), reader.token().text)
}

fn parse(text: &str) -> Option<(usize, usize, String)> {
    let (at, word) = text.split_once(' ').unwrap_or((text, ""));
    let (chapter, index) = at.split_once(':')?;
    Some((chapter.parse().ok()?, index.parse().ok()?, word.into()))
}

/// Every word as it comes, so the last line says where the reading had got to, however it ended.
fn tell(app: &Rc<App>) {
    let weak = Rc::downgrade(app);
    *app.on_frame.borrow_mut() = Some(Box::new(move |_, changed| {
        if changed == Changed::Word
            && let Some(app) = weak.upgrade()
            && let Some(reader) = &app.model.borrow().reader
        {
            println!("at {}", say(reader));
            let _ = std::io::stdout().flush();
        }
    }));
}

pub async fn run(app: &Rc<App>) -> bool {
    let t = T::new(app);
    let phase = value("--phase").unwrap_or_default();
    if app.model.borrow().books.is_empty() {
        shelve(&t, &[("a", 4)], 10, 40);
    }
    t.open_id("a").await;
    match phase.as_str() {
        "read" | "run" => {
            t.check("the book opens at the start", t.at() == (0, 0));
            tell(app);
            t.key(L).await;
            t.key(L).await;
            t.key(SPACE).await;
            t.check("it reads", t.playing_within(1.0, true).await);
            if phase == "run" {
                // Until the script kills it.
                wait(60.0).await;
                return false;
            }
            wait(7.3).await;
            t.check("still reading when it quits", t.playing() && t.at().0 == 2 && t.at().1 > 20);
            // Quit while reading, the way the menu does: the hardest case.
            app.quit();
        }
        "check" | "lost" => {
            let Some((chapter, index, word)) = value("--last").and_then(|v| parse(&v)) else {
                t.check("told where it had got to", false);
                return false;
            };
            let now = t.at();
            println!("  reopened at {}:{} {}; reading had got to {chapter}:{index} {word}", now.0, now.1, t.word());
            if phase == "check" {
                t.check("quit and reopened: the same word", now == (chapter, index) && t.word() == word && !t.playing());
            } else {
                // The time the words between took at this speed.
                let lost = app.model.borrow().reader.as_ref().map_or(f64::NAN, |r| {
                    let between: f64 = r.chapter().tokens.get(now.1..index).map_or(f64::NAN, |w| w.iter().map(|w| w.weight).sum());
                    between * 60.0 / r.wpm() as f64
                });
                t.check(format!("killed while reading: {lost:.1} s lost"), now.0 == chapter && now.1 <= index && lost < 5.0);
            }
            // Space starts the sentence again after being away.
            let start = t.at().1 - t.at().1 % 5;
            t.key(SPACE).await;
            until(1.0, || t.playing()).await;
            t.check("and Space starts that sentence again", t.playing() && (start..=start + 1).contains(&t.at().1));
            t.key(SPACE).await;
        }
        _ => {
            t.check("needs --phase", false);
        }
    }
    t.ok()
}
