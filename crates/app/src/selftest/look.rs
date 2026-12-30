//! Saves pictures of the window to look at: `--out FOLDER`, `--at CHAPTER:WORD`, `--playing`.

use std::io::Write;
use std::path::Path;
use std::rc::Rc;

use slint::ComponentHandle;

use super::{has, open_book, press, value, wait};
use crate::app::App;

pub async fn run(app: &Rc<App>) -> bool {
    let Some(out) = value("--out") else { return false };
    if !open_book(app) {
        return false;
    }
    let at = value("--at").unwrap_or("0:0".into());
    let (chapter, word) = at.split_once(':').unwrap_or((&at, "0"));
    if let Some(reader) = &mut app.model.borrow_mut().reader {
        reader.go_to_chapter(chapter.parse().unwrap_or(0));
        reader.jump(word.parse().unwrap_or(0));
    }
    app.refresh();
    wait(0.6).await;
    if has("--playing") {
        press(app, 49, " ");
        wait(1.0).await;
    }
    save(app, &Path::new(&out).join(format!("{}.ppm", value("--name").unwrap_or("look".into()))))
}

pub fn save(app: &App, path: &Path) -> bool {
    let Ok(shot) = app.ui.window().take_snapshot() else { return false };
    let mut bytes = format!("P6 {} {} 255\n", shot.width(), shot.height()).into_bytes();
    bytes.extend(shot.as_slice().iter().flat_map(|p| [p.r, p.g, p.b]));
    std::fs::File::create(path).and_then(|mut f| f.write_all(&bytes)).is_ok()
}
