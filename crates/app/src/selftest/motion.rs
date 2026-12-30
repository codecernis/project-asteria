//! Keys pressed in the middle of the opening and closing cover are never lost, and end it at once.

use std::rc::Rc;

use slint::ComponentHandle;

use super::harness::*;
use super::{until, wait};
use crate::app::App;
use crate::ui::Flight;

pub async fn run(app: &Rc<App>) -> bool {
    let t = T::new(app);
    shelve(&t, &[("a", 4), ("b", 4), ("c", 4)], 4, 20);
    wait(0.5).await;
    let to = app.ui.global::<Flight>();
    let flying = || to.get_flying();
    let (width, height) = t.size();
    let density = f64::from(app.ui.window().scale_factor());
    let page = app.screen.borrow().colours.page;

    // The cover flies, and the first frame isn't already where it's going.
    t.down(RETURN);
    t.up(RETURN);
    t.check("Return opens the book with its cover flying", until(0.3, || t.open() && flying()).await && to.get_leaving());
    if let Some(picture) = shot(app.ui.window()) {
        let (x, y) = (width / 2.0 - 120.0, height / 2.0 - 190.0);
        t.check("the cover doesn't flash up at full size where it's going", near(pixel(&picture, x, y, density), page, 8));
    }
    wait(0.7).await;
    t.check("and it lands by itself", !flying());

    // Closing: the library's own copy is covered until the flying one lands on it.
    t.down(ESC);
    t.up(ESC);
    until(0.3, || !t.open() && flying()).await;
    if let Some(picture) = shot(app.ui.window()) {
        let (x, y) = (f64::from(to.get_to_x() + to.get_to_width() / 2.0), f64::from(to.get_to_y() + to.get_to_width() * 0.75));
        t.check("the closing cover isn't there twice", near(pixel(&picture, x, y, density), page, 8));
    }
    wait(0.7).await;

    // A key in the middle of each.
    let press = |key: K| {
        t.down(key);
        t.up(key);
    };
    press(RETURN);
    until(0.3, flying).await;
    wait(0.05).await;
    press(SPACE);
    t.check("Space in the middle of opening ends it and reads", until(0.2, || !flying() && t.playing()).await);
    press(SPACE);
    t.playing_within(1.0, false).await;
    press(ESC);
    until(0.3, || !t.open() && flying()).await;
    wait(0.05).await;
    press(RIGHT);
    t.check("an arrow in the middle of closing ends it and moves", until(0.2, || !flying() && app.model.borrow().selected == 1).await);
    wait(0.5).await;

    for (name, key) in [("l", L), ("t", T_KEY), ("m", M)] {
        press(RETURN);
        until(0.3, || t.open() && flying()).await;
        wait(0.05).await;
        let was = (t.at(), app.model.borrow().minimap_visible);
        press(key);
        let done = until(0.3, || match name {
            "l" => t.at().0 == was.0.0 + 1,
            "t" => app.model.borrow().chapter_list.is_some(),
            _ => app.model.borrow().minimap_visible != was.1,
        }).await;
        t.check(format!("{name} in the middle of opening is heard, and ends it"), done && !flying());
        if app.model.borrow().chapter_list.is_some() {
            t.key(ESC).await;
        }
        t.key(ESC).await;
        wait(0.6).await;
    }

    press(RETURN);
    wait(0.05).await;
    press(ESC);
    wait(0.05).await;
    press(RETURN);
    wait(0.05).await;
    press(ESC);
    wait(0.05).await;
    press(RETURN);
    t.check("Return, Esc, Return, Esc, Return in a quarter of a second: the book is open", until(1.0, || t.open()).await);
    wait(0.7).await;
    t.check("and nothing is left over it", !flying() && t.open());
    press(ESC);
    press(SPACE);
    t.check("Esc and Space together: opened again and not lost", until(1.0, || t.open()).await);
    t.ok()
}
