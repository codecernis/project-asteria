//! What opens over the reader: the big page while `m` is held, and the chapter list.

use std::ops::Range;
use std::rc::Rc;

use asteria_core::Reader;
use asteria_shell::palette::Palette;
use asteria_shell::word::Typeface;
use slint::{ComponentHandle, ModelRc, VecModel};

use crate::model::{ChapterList, Model};
use crate::page::{Drawn, Page};
use crate::screen::image;
use crate::ui::{Book, ChapterRow, Over as To, Tile};

const ROW: f64 = 30.0;
const EDGE: f64 = 6.0;

#[derive(Default)]
pub struct Over {
    page: Option<Page>,
    pieces: Drawn<Tile>,
    list: Option<(ChapterList, usize)>,
    rows: Range<usize>,
}

impl Over {
    pub fn page(&mut self) -> Option<&mut Page> {
        self.page.as_mut()
    }

    pub fn undress(&mut self) {
        (self.page, self.list) = (None, None);
        self.pieces.0.clear();
    }

    pub fn show(&mut self, model: &Model, face: &Rc<Typeface>, colours: &Palette, ui: &Book) {
        let to = ui.global::<To>();
        self.show_page(model, face, colours, ui, &to);
        self.show_list(model, ui, &to);
    }

    fn show_page(&mut self, model: &Model, face: &Rc<Typeface>, colours: &Palette, ui: &Book, to: &To) {
        let (Some(reader), Some(_)) = (&model.reader, model.zoom) else {
            if self.page.is_some() {
                self.page = None;
                self.pieces.0.clear();
                to.set_page_shown(false);
                to.set_tiles(ModelRc::default());
            }
            return;
        };
        let density = f64::from(ui.window().scale_factor());
        let window = ui.window().size().to_logical(density as f32);
        let (width, height) = ((f64::from(window.width) * 0.64).round(), (f64::from(window.height) * 0.76).round());
        let fits = |page: &Page| Rc::ptr_eq(page.chapter(), reader.chapter()) && page.width == width && f64::from(to.get_page_height()) == height;
        if !self.page.as_ref().is_some_and(fits) {
            to.set_page_width(width as f32);
            to.set_page_height(height as f32);
            self.pieces.0.clear();
            self.page = Some(Page::new(reader.chapter().clone(), face.clone(), width, height, reader.index()));
        }
        if let Some(page) = &mut self.page {
            for stale in page.go(reader.index()) {
                self.pieces.0.remove(&stale);
            }
        }
        self.show_pieces(colours, density, to);
        to.set_page_shown(true);
    }

    pub fn scroll(&mut self, by: f64, colours: &Palette, ui: &Book) {
        let Some(page) = &mut self.page else { return };
        page.scroll_to(page.offset() - by);
        self.show_pieces(colours, f64::from(ui.window().scale_factor()), &ui.global::<To>());
    }

    fn show_pieces(&mut self, colours: &Palette, density: f64, to: &To) {
        let Some(page) = &self.page else { return };
        let (seen, _) = page.wanted();
        let mut fresh = false;
        for i in seen.clone() {
            fresh |= self.draw(i, colours, density);
        }
        self.pieces.keep_near(&seen);
        if fresh {
            self.hand_over(to);
        }
        let Some(page) = &self.page else { return };
        let band = page.band();
        to.set_page_offset(page.offset() as f32);
        to.set_page_band_y(band.y as f32);
        to.set_page_band_height(band.height as f32);
        to.set_more_above(page.more_above());
        to.set_more_below(page.more_below());
    }

    fn hand_over(&self, to: &To) {
        to.set_tiles(ModelRc::new(VecModel::from(self.pieces.0.values().cloned().collect::<Vec<_>>())));
    }

    fn draw(&mut self, i: usize, colours: &Palette, density: f64) -> bool {
        let Some(page) = &self.page else { return false };
        if self.pieces.0.contains_key(&i) {
            return false;
        }
        let piece = page.draw(i, colours, density);
        let height = f64::from(piece.picture.height) / density;
        self.pieces.0.insert(i, Tile { picture: image(&piece.picture), y: piece.y as f32, height: height as f32 });
        true
    }

    /// With time to spare, the piece that comes next. Returns whether there may be more to do.
    pub fn look_ahead(&mut self, colours: &Palette, ui: &Book) -> bool {
        let Some(page) = &self.page else { return false };
        let Some(next) = page.wanted().1.into_iter().find(|i| !self.pieces.0.contains_key(i)) else { return false };
        self.draw(next, colours, f64::from(ui.window().scale_factor()));
        self.hand_over(&ui.global::<To>());
        true
    }

    // The chapter list

    fn show_list(&mut self, model: &Model, ui: &Book, to: &To) {
        let (Some(reader), Some(list)) = (&model.reader, &model.chapter_list) else {
            if self.list.take().is_some() {
                to.set_list_shown(false);
                to.set_rows(ModelRc::default());
            }
            return;
        };
        let was = self.list.take();
        let count = list.matches.len();
        to.set_count(count as i32);
        if was.is_none() {
            to.set_query("".into());
            to.set_list_shown(true);
        }
        let window = ui.window().size().to_logical(ui.window().scale_factor());
        let rows = count.max(2) as f64 * ROW + 2.0 * EDGE;
        let height = (f64::from(window.height) * 0.7).round().min(49.0 + rows);
        to.set_list_height(height as f32);
        let room = height - 49.0;
        // The picked row in the middle when it opens, at the top after a search, or just in view.
        let row = EDGE + list.selected as f64 * ROW;
        let most = (count as f64 * ROW + 2.0 * EDGE - room).max(0.0);
        let now = -f64::from(to.get_list_scroll());
        let scroll = match &was {
            None => row + ROW / 2.0 - room / 2.0,
            Some((was, _)) if was.matches != list.matches => row - EDGE,
            Some((was, _)) if was.selected != list.selected => now.min(if list.selected == 0 { 0.0 } else { row }).max(row + ROW - room),
            Some(_) => now,
        };
        to.set_list_scroll(-scroll.clamp(0.0, most) as f32);
        self.list = Some((list.clone(), reader.chapter_index()));
        self.rows = 0..0;
        self.show_rows(reader, ui);
    }

    /// Only the rows in view: a book can have thousands of chapters.
    pub fn show_rows(&mut self, reader: &Reader, ui: &Book) {
        let to = ui.global::<To>();
        let Some((list, current)) = &self.list else { return };
        let first = ((-f64::from(to.get_list_scroll()) - EDGE) / ROW).max(0.0) as usize;
        let last = (first + (f64::from(to.get_list_height()) / ROW) as usize + 2).min(list.matches.len());
        if self.rows == (first..last) && !self.rows.is_empty() {
            return;
        }
        self.rows = first..last;
        let chapters = &reader.book().chapters;
        let rows: Vec<ChapterRow> = (first..last).map(|row| {
            let chapter = list.matches[row];
            ChapterRow {
                row: row as i32, title: chapters.get(chapter).map(|c| c.title.as_str()).unwrap_or_default().into(), number: (chapter + 1).to_string().into(),
                current: chapter == *current, picked: row == list.selected,
            }
        }).collect();
        to.set_rows(ModelRc::new(VecModel::from(rows)));
    }
}

