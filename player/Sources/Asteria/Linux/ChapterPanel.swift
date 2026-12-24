import CGtk
import Foundation
import PlayerCore

/// The chapter list (`t`): a search field over the chapters it finds.
final class ChapterPanel {
    let dim: Widget
    let panel: Widget
    private let model: AppModel
    private let field: Widget
    private var rows: Widget!
    private var scroll = 0.0
    private var room = CGSize(width: 960, height: 600)
    private var last: (matches: [Int], open: Bool) = ([], false)
    private static let rowHeight = 30.0
    private static let headerHeight = 49.0

    init(model: AppModel) {
        self.model = model
        // Dims the page, and a click outside closes the list.
        dim = canvas { cr, w, h in paint(cr, Ink(0, 0.35), CGRect(x: 0, y: 0, width: w, height: h)) }
        field = gtk_entry_new()
        style(field, "search")
        gtk_entry_set_placeholder_text(field.to(GtkEntry.self), "Search chapters")
        panel = stack(GTK_ORIENTATION_VERTICAL, 0, css: "float")
        gtk_widget_set_halign(panel, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(panel, GTK_ALIGN_START)
        gtk_widget_set_overflow(panel, GTK_OVERFLOW_HIDDEN)
        rows = canvas { [unowned self] in draw($0, $1, $2) }
        gtk_widget_set_vexpand(rows, 1)
        for part in [field, stack(GTK_ORIENTATION_HORIZONTAL, css: "line"), rows!] { gtk_box_append(panel.to(GtkBox.self), part) }

        onPress(dim, "released") { _, _, _ in model.closeChapterList() }
        onPress(rows, "released") { [unowned self] _, _, y in model.chooseChapter(at: Int((y + scroll - 6) / Self.rowHeight)) }
        onScroll(rows, line: 3 * Self.rowHeight) { [unowned self] dy in move(to: scroll + dy) }
        on(field.raw, "changed") { [field] in model.searchChapters(String(cString: gtk_editable_get_text(field.opaque))) }
        onResize(rows) { [unowned self] _, _ in reveal(centred: true) }
    }

    /// Keeps its size in step with the page under it.
    func follow(_ page: Widget) {
        onResize(dim) { [unowned self] w, h in
            room = CGSize(width: w, height: h)
            DispatchQueue.main.async { MainActor.assumeIsolated { self.fit() } }
        }
        observe { [unowned self] in
            let (open, matches) = (model.chapterListVisible, model.chapterMatches)
            _ = (model.chapterSelected, model.settings.theme)
            show(dim, open)
            show(panel, open)
            fit()
            if open, !last.open {
                gtk_editable_set_text(field.opaque, "")
                gtk_widget_grab_focus(field)
                reveal(centred: true)
            } else if matches != last.matches {
                scroll = 0
            } else {
                reveal(centred: false)
            }
            last = (matches, open)
            gtk_widget_queue_draw(rows)
        }
    }

    /// As tall as its rows, up to 70% of the window. The top stays put as you type.
    private var height: Double {
        min((room.height * 0.7).rounded(), Self.headerHeight + Double(max(model.chapterMatches.count, 2)) * Self.rowHeight + 12)
    }

    private func fit() {
        gtk_widget_set_size_request(panel, 440, gint(height))
        gtk_widget_set_margin_top(panel, gint(room.height * 0.15))
    }

    private var view: Double { height - Self.headerHeight }

    private func move(to y: Double) {
        scroll = min(max(y, 0), max(Double(model.chapterMatches.count) * Self.rowHeight + 12 - view, 0))
        gtk_widget_queue_draw(rows)
    }

    private func reveal(centred: Bool) {
        let top = 6 + Double(model.chapterSelected) * Self.rowHeight
        if centred { return move(to: top + Self.rowHeight / 2 - view / 2) }
        if top - 6 < scroll { move(to: top - 6) } else if top + Self.rowHeight + 6 > scroll + view { move(to: top + Self.rowHeight + 6 - view) }
    }

    private func draw(_ cr: OpaquePointer, _ w: Double, _ h: Double) {
        guard let book = model.reader?.book else { return }
        guard !model.chapterMatches.isEmpty else {
            let none = Words("No chapters match.", Ink(\.subtext), Typeface(size: 13))
            return none.draw(cr, (w - none.size.width) / 2, (h - none.size.height) / 2)
        }
        let first = max(Int((scroll - 6) / Self.rowHeight), 0)
        for row in first..<min(first + Int(h / Self.rowHeight) + 2, model.chapterMatches.count) {
            let chapter = model.chapterMatches[row]
            let (picked, current) = (row == model.chapterSelected, chapter == model.reader?.chapterIndex)
            let r = CGRect(x: 6, y: 6 + Double(row) * Self.rowHeight - scroll, width: w - 12, height: Self.rowHeight)
            if picked { paint(cr, Ink(\.surface), r, radius: 6) }
            if current { paint(cr, Ink(\.red), CGRect(x: r.minX + 4, y: r.midY - 8, width: 3, height: 16), radius: 1.5) }
            let number = Words(String(chapter + 1), Ink(picked ? \.subtext : \.faint), Typeface(size: 13, evenDigits: true))
            number.draw(cr, r.maxX - 14 - number.size.width, r.midY - number.size.height / 2)
            let title = Words(
                book.chapters.indices.contains(chapter) ? book.chapters[chapter].title : "", Ink(\.text),
                Typeface(size: 14, weight: current ? 600 : 400), width: r.width - 28 - number.size.width - 12, lines: 1)
            title.draw(cr, r.minX + 14, r.midY - title.size.height / 2)
        }
    }
}
