//! The menus, the Settings window, and what opens over the reader.

use std::rc::Rc;

use slint::winit_030::WinitWindowAccessor;
use slint::winit_030::winit::window::Fullscreen;
use slint::ComponentHandle;

use super::{App, on};
use crate::platform;
use crate::settings::SettingsPage;
use crate::ui::{Choices, Menus, Over as To};

impl App {
    pub(super) fn connect_menus(self: &Rc<App>) {
        let weak = Rc::downgrade(self);
        self.ui.global::<Menus>().on_chosen(move |what| if let Some(app) = weak.upgrade() { app.choose_menu(&what) });

        let to = self.ui.global::<To>();
        let weak = Rc::downgrade(self);
        to.on_page_scrolled(move |by| if let Some(app) = weak.upgrade() {
            app.over.borrow_mut().scroll(f64::from(by), &app.screen.borrow().colours, &app.ui);
        });
        let weak = Rc::downgrade(self);
        to.on_page_picked(move |x, y| if let Some(app) = weak.upgrade() {
            let token = app.over.borrow_mut().page().map(|page| page.pick(f64::from(x), f64::from(y)));
            if let Some(token) = token {
                app.model.borrow_mut().zoom_pick(token, platform::now());
                app.refresh();
            }
        });
        let weak = Rc::downgrade(self);
        to.on_searched(move |query| if let Some(app) = weak.upgrade() {
            app.model.borrow_mut().search_chapters(&query);
            app.refresh();
        });
        let weak = Rc::downgrade(self);
        to.on_chosen(move |row| if let Some(app) = weak.upgrade() {
            app.model.borrow_mut().choose_chapter(row as usize, platform::now());
            app.refresh();
        });
        to.on_closed(on(self, |app| {
            app.model.borrow_mut().close_chapter_list();
            app.refresh();
        }));
        to.on_scrolled(on(self, |app| if let Some(reader) = &app.model.borrow().reader {
            app.over.borrow_mut().show_rows(reader, &app.ui);
        }));
    }

    pub fn choose_menu(self: &Rc<App>, what: &str) {
        let settings = self.settings.borrow().clone().filter(|page| page.focused());
        match what {
            "settings" => self.open_settings(),
            "quit" => self.quit(),
            "import" => self.choose_books(),
            "delete" if self.can_delete() => self.delete_target(),
            "bigger" | "smaller" => {
                let step = asteria_core::settings::TEXT_STEP;
                self.model.borrow_mut().change_text(if what == "bigger" { step } else { -step });
                self.refresh();
            }
            "close" => match settings {
                Some(page) => page.close(),
                None => self.quit(),
            },
            "minimize" => {
                let window = settings.as_ref().map_or_else(|| self.ui.window(), |page| page.ui.window());
                window.with_winit_window(|window| window.set_minimized(true));
            }
            "full" => {
                self.ui.window().with_winit_window(|window| {
                    window.set_fullscreen(window.fullscreen().is_none().then_some(Fullscreen::Borderless(None)));
                });
            }
            _ => {}
        }
    }

    /// Items only where they belong.
    pub(super) fn show_menus(&self) {
        let to = self.ui.global::<Menus>();
        to.set_can_import(self.can_import());
        to.set_can_delete(self.can_delete());
    }

    // Settings

    /// ⌘, : one window, made on first use and brought back after that.
    pub fn open_settings(self: &Rc<App>) {
        if self.settings.borrow().is_none() {
            match SettingsPage::new(self) {
                Ok(page) => *self.settings.borrow_mut() = Some(page),
                Err(error) => return eprintln!("Settings couldn't open its window: {error}"),
            }
        }
        let page = self.settings.borrow().clone();
        if let Some(page) = page {
            page.show(self);
            let _ = page.ui.show();
            page.ui.window().with_winit_window(|window| window.focus_window());
        }
    }

    pub fn settings_tab(self: &Rc<App>, tab: i32) {
        let page = self.settings.borrow().clone();
        if let Some(page) = page {
            page.ui.global::<Choices>().set_tab(tab);
            page.show(self);
        }
    }

    pub(super) fn show_settings(self: &Rc<App>) {
        // Words go past many times a second, and nothing on that page follows them.
        if self.model.borrow().playing() {
            return;
        }
        let page = self.settings.borrow().clone();
        if let Some(page) = page.filter(|page| page.ui.window().is_visible()) {
            page.show(self);
        }
    }
}
