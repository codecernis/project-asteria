//! Puts the library on the screen: the grid of covers, the rows of what's being imported, and what's wrong with the folder.

use std::collections::HashMap;
use std::rc::Rc;

use asteria_core::stable_hash::stable_hash;
use asteria_core::{Access, BookInfo};
use asteria_shell::faces::{self, Family, Weight};
use asteria_shell::palette::Palette;
use asteria_shell::text::{Paragraphs, Piece};
use asteria_shell::word::{Others, Picture, Typeface};
use slint::{ComponentHandle, Image, Model as _, ModelRc, VecModel};

use crate::covers::{self, Cover, Covers};
use crate::importer::{Importer, State};
use crate::model::Model;
use crate::screen::image;
use crate::ui::{Book, Cell, Drawn, ImportRow, Shelf as To};
use crate::wording::{self, GridColumns};

/// Room for the ring around a cover at the edge.
const RIM: f64 = 6.0;
/// The grid's margins, and the space above its first row and below its last.
const MARGIN: f64 = 40.0;
const TOP: f64 = 12.0;
const BOTTOM: f64 = 36.0;

pub struct Shelf {
    pub covers: Covers,
    heading: Typeface,
    title: Typeface,
    bold: Typeface,
    /// Drawn once each: titles, and covers made from them.
    titles: HashMap<String, (Drawn, Image)>,
    cells: Rc<VecModel<Cell>>,
    /// What the cells show, to change only those that differ.
    columns: GridColumns,
    density: f32,
    dressed: bool,
}

impl Shelf {
    pub fn new(covers: Covers, others: &Rc<Others>) -> Shelf {
        let face = |weight| faces::open(Family::Serif, weight, others);
        Shelf {
            covers, heading: face(Weight::Medium), title: face(Weight::Regular), bold: face(Weight::Semibold), titles: HashMap::new(),
            cells: Rc::default(), columns: GridColumns::new(800.0), density: 2.0, dressed: false,
        }
    }

    /// New colours or a new screen: everything's drawn again.
    pub fn undress(&mut self) {
        self.titles.clear();
        self.dressed = false;
    }

    /// The cell under a point of the grid.
    pub fn index(&self, x: f64, y: f64, total: usize) -> Option<usize> {
        self.columns.index(x - RIM, y - TOP, total)
    }

    fn place(&self, i: usize) -> (f64, f64) {
        let (row, column) = (i / self.columns.count, i % self.columns.count);
        (RIM + column as f64 * (GridColumns::CELL + self.columns.gap), TOP + row as f64 * (GridColumns::CELL_HEIGHT + GridColumns::ROW_GAP))
    }

    /// A cover's place in the window, if all of it is in view.
    pub fn cover_in_window(&self, i: usize, ui: &Book) -> Option<[f32; 4]> {
        let to = ui.global::<To>();
        let (x, y) = self.place(i);
        let (x, y) = (x as f32 + to.get_grid_x(), y as f32 + to.get_grid_y() + to.get_scroll());
        let bottom = to.get_grid_y() + to.get_grid_height();
        (y >= to.get_grid_y() - 8.0 && y + covers::SIZE.1 <= bottom + 8.0).then_some([x, y, covers::SIZE.0, covers::SIZE.1])
    }

    /// A book's cover as a picture, if it's known yet.
    pub fn art(&mut self, book: &BookInfo, colours: &Palette) -> Option<Image> {
        match self.covers.of(&book.id) {
            Cover::Ready(image) => Some(image),
            Cover::None => Some(self.drawn(book, colours).1),
            Cover::Unknown => None,
        }
    }

    pub fn load_covers(&mut self, model: &Model) {
        let files = model.books.iter().map(|b| (b.id.clone(), model.library.pack_folder(&b.id).join("cover.jpg"))).collect();
        self.covers.load(files, self.density);
    }

    pub fn show(&mut self, model: &mut Model, importer: &Importer, colours: &Palette, ui: &Book) {
        let to = ui.global::<To>();
        let window = ui.window();
        let (density, width) = (window.scale_factor(), f64::from(window.size().width) / f64::from(window.scale_factor()));
        if self.density != density {
            self.density = density;
            self.undress();
            self.load_covers(model);
        }
        if !self.dressed {
            self.dressed = true;
            to.set_heading(self.heading_picture("Library", 32.0, colours));
            to.set_name(self.name_picture(colours));
            to.set_empty(self.heading_picture("No books yet", 28.0, colours));
            to.set_missing(self.heading_picture("Can't find your library folder.", 24.0, colours));
        }
        self.columns = GridColumns::new(width - 2.0 * MARGIN);
        model.columns = self.columns.count;
        self.show_rows(importer, &to);
        to.set_ready(model.access == Access::Ready);
        to.set_read_only(model.access == Access::ReadOnly);
        to.set_gone(model.access == Access::Missing);
        to.set_folder(model.library.books_folder().to_string_lossy().as_ref().into());
        self.show_cells(model, colours, &to);
        let rows = model.books.len().div_ceil(self.columns.count) as f64;
        to.set_content_height((TOP + BOTTOM + rows * GridColumns::CELL_HEIGHT + (rows - 1.0).max(0.0) * GridColumns::ROW_GAP) as f32);
        to.set_ring_glides(model.ring_glides);
        to.set_selected(if model.books.is_empty() { -1 } else { model.selected as i32 });
        let (x, y) = self.place(model.selected);
        to.set_ring_x(x as f32);
        to.set_ring_y(y as f32);
        let hovered = model.hovered.filter(|&i| i < model.books.len());
        if let Some(i) = hovered {
            let (x, y) = self.place(i);
            to.set_lifted_cover(self.cells.row_data(i).map(|c| c.cover).unwrap_or_default());
            to.set_lifted_x(x as f32);
            to.set_lifted_y(y as f32);
        }
        to.set_lifted(hovered.map_or(-1, |i| i as i32));
    }

    /// Scrolls just enough to have the picked book in view.
    pub fn reveal(&self, i: usize, ui: &Book) {
        let to = ui.global::<To>();
        let (tall, whole) = (f64::from(to.get_grid_height()), f64::from(to.get_content_height()));
        let y = self.place(i).1;
        let (first, last) = (i < self.columns.count, y + GridColumns::CELL_HEIGHT);
        let mut scroll = -f64::from(to.get_scroll());
        if y < scroll {
            scroll = if first { 0.0 } else { y };
        } else if last > scroll + tall {
            scroll = last - tall;
        }
        to.set_scroll(-scroll.clamp(0.0, (whole - tall).max(0.0)) as f32);
    }

    fn show_cells(&mut self, model: &Model, colours: &Palette, to: &To) {
        for (i, book) in model.books.iter().enumerate() {
            let (x, y) = self.place(i);
            let cover = self.covers.of(&book.id);
            let (title, made) = self.drawn(book, colours);
            let fraction = model.fraction(book);
            let cell = Cell {
                x: x as f32, y: y as f32, known: !matches!(cover, Cover::Unknown), title,
                cover: match cover {
                    Cover::Ready(image) => image,
                    Cover::None => made,
                    Cover::Unknown => Image::default(),
                },
                label: wording::progress(fraction).into(), fraction: fraction as f32, name: start(&book.title).into(),
            };
            match self.cells.row_data(i) {
                Some(was) if was == cell => {}
                Some(_) => self.cells.set_row_data(i, cell),
                None => self.cells.push(cell),
            }
        }
        while self.cells.row_count() > model.books.len() {
            self.cells.remove(self.cells.row_count() - 1);
        }
        if to.get_cells().row_count() != self.cells.row_count() || self.cells.row_count() == 0 {
            to.set_cells(ModelRc::from(self.cells.clone()));
        }
    }

    /// The title under a cover, two lines of it, and the cover to use if the book has none.
    fn drawn(&mut self, book: &BookInfo, colours: &Palette) -> (Drawn, Image) {
        let words = start(&book.title);
        let key = format!("{}\n{words}", book.id);
        if let Some(known) = self.titles.get(&key) {
            return known.clone();
        }
        let piece = |ink| [Piece { text: start(&book.title).into(), ink, behind: None }];
        let title = Paragraphs::new(&self.title, &piece(colours.text), 14.0, covers::SIZE.0, 0.0).at_most(&self.title, 2);
        let title = drawn(&title, self.density);
        let made = if matches!(self.covers.of(&book.id), Cover::None) { image(&self.made_cover(book, colours)) } else { Image::default() };
        // A cover isn't known to be missing until its file has been looked for.
        if !matches!(self.covers.of(&book.id), Cover::Unknown) {
            self.titles.insert(key, (title.clone(), made.clone()));
        }
        (title, made)
    }

    /// The title on a theme colour, the same colour every time for a book.
    fn made_cover(&self, book: &BookInfo, colours: &Palette) -> Picture {
        let choices = [colours.system, colours.message, colours.title, colours.error];
        let back = choices[(stable_hash(&book.id) % choices.len() as u64) as usize];
        let (width, height) = ((covers::SIZE.0 * self.density).round() as u32, (covers::SIZE.1 * self.density).round() as u32);
        let [r, g, b] = [16, 8, 0].map(|s| (back >> s & 0xFF) as u8);
        let mut pixels = [r, g, b, 255].repeat((width * height) as usize);
        let (wide, tall) = (covers::SIZE.0 - 36.0, covers::SIZE.1 - 36.0);
        let lay = |size: f32| {
            Paragraphs::new(&self.bold, &[Piece { text: start(&book.title).into(), ink: colours.page, behind: None }], size, wide, 0.0)
        };
        // Smaller until it fits, down to half.
        let page = (11..=22).rev().map(|size| lay(size as f32)).find(|p| p.height <= tall && !p.spills()).unwrap_or_else(|| lay(11.0));
        let page = page.at_most(&self.bold, (tall / self.bold.line(11.0).1) as usize).centred();
        if let Some(text) = page.draw(self.density) {
            let (left, top) = ((width - text.width.min(width)) / 2, (height - text.height.min(height)) / 2);
            for y in 0..text.height.min(height) {
                for x in 0..text.width.min(width) {
                    let (from, at) = (((y * text.width + x) * 4) as usize, (((y + top) * width + x + left) * 4) as usize);
                    let cover = u32::from(text.pixels[from + 3]);
                    for k in 0..3 {
                        pixels[at + k] = (u32::from(text.pixels[from + k]) + u32::from(pixels[at + k]) * (255 - cover) / 255) as u8;
                    }
                }
            }
        }
        covers::round_corners(&mut pixels, width, height, covers::RADIUS * self.density);
        Picture { pixels, width, height, left: 0, top: 0 }
    }

    fn show_rows(&self, importer: &Importer, to: &To) {
        // What needs an answer or went wrong comes first, then what's running.
        let (first, then): (Vec<_>, Vec<_>) = importer.jobs.iter().partition(|j| j.needs_you());
        let rows: Vec<ImportRow> = first.into_iter().chain(then).map(|job| {
            let (state, fraction, reason) = match &job.state {
                State::Waiting => (0, 0.0, ""),
                State::Working(done) => (1, *done, ""),
                State::Asking => (2, 0.0, ""),
                State::Done => (3, 1.0, ""),
                State::Failed(why) => (4, 0.0, why.as_str()),
            };
            ImportRow { id: job.id as i32, name: job.name().into(), state, fraction: fraction as f32, reason: reason.into() }
        }).collect();
        to.set_asking(rows.iter().filter(|r| r.state == 2).count() as i32);
        // Rows are changed in place, so one that's there already doesn't arrive again.
        let model = to.get_rows();
        match model.as_any().downcast_ref::<VecModel<ImportRow>>().filter(|m| m.row_count() == rows.len()) {
            Some(model) => rows.into_iter().enumerate().filter(|(i, row)| model.row_data(*i).as_ref() != Some(row)).for_each(|(i, row)| model.set_row_data(i, row)),
            None => to.set_rows(ModelRc::new(VecModel::from(rows))),
        }
    }

    fn heading_picture(&self, text: &str, size: f32, colours: &Palette) -> Drawn {
        let width = self.heading.width(text, size).ceil() + 2.0;
        drawn(&Paragraphs::new(&self.heading, &[Piece { text: text.into(), ink: colours.text, behind: None }], size, width, 0.0), self.density)
    }

    /// The window has no title of its own, so the name sits in the bar, level with the window's buttons.
    fn name_picture(&self, colours: &Palette) -> Drawn {
        let width = self.title.width("Asteria", 13.0).ceil() + 2.0;
        drawn(&Paragraphs::new(&self.title, &[Piece { text: "Asteria".into(), ink: colours.secondary, behind: None }], 13.0, width, 0.0), self.density)
    }
}

/// No cover or question shows more of a title than this, and laying out a title of a million letters takes seconds.
pub fn start(title: &str) -> &str {
    title.char_indices().nth(400).map_or(title, |(end, _)| &title[..end])
}

fn drawn(page: &Paragraphs, density: f32) -> Drawn {
    match page.draw(density) {
        Some(p) => Drawn { picture: image(&p), width: p.width as f32 / density, height: p.height as f32 / density },
        None => Drawn::default(),
    }
}
