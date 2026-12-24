import CGtk
import Foundation
import PlayerCore

/// The library: imports on their way, then the covers.
final class LibraryPage {
    let widget: Widget
    private let model: AppModel
    private let rows: Widget
    private let grid: CoverGrid
    private var rowsShown = ""

    init(model: AppModel) {
        self.model = model
        rows = stack(GTK_ORIENTATION_VERTICAL, 6)
        grid = CoverGrid(model: model)
        let add = button("Import") { model.chooseBooks() }
        let gear = button("Settings") { model.openSettings() }
        let head = stack(GTK_ORIENTATION_HORIZONTAL, 8, [label("Library", css: "big"), spacer(), gear, add])
        gtk_widget_set_margin_bottom(head, 12)

        let notice = stack(GTK_ORIENTATION_HORIZONTAL, 12, [
            label("This folder is read-only. You can read, but not import or delete.", wraps: true), spacer(),
            button("Choose folder…") { model.chooseLibraryFolder() },
        ], css: "panel row")
        gtk_widget_set_margin_bottom(notice, 12)

        func centred(_ children: [Widget]) -> Widget {
            for child in children { gtk_widget_set_halign(child, GTK_ALIGN_CENTER) }
            let box = stack(GTK_ORIENTATION_VERTICAL, 10, children)
            fill(box)
            gtk_widget_set_valign(box, GTK_ALIGN_CENTER)
            gtk_widget_set_margin_bottom(box, 60)
            return box
        }
        let invitation = label("No books yet", css: "medium")
        let empty = centred([invitation, label("Drop EPUB files here, or click Import.", css: "subtext")])
        let path = label("", css: "path", wraps: true)
        gtk_label_set_selectable(path.opaque, 1)
        gtk_widget_set_focusable(path, 0)
        gtk_label_set_justify(path.opaque, GTK_JUSTIFY_CENTER)
        let missing = centred([label("Can't find your library folder.", css: "medium"), path, button("Choose folder…") { model.chooseLibraryFolder() }])

        widget = stack(GTK_ORIENTATION_VERTICAL, 0, [head, rows, notice, grid.widget, empty, missing])
        // The ring needs room at the edges, and the covers still line up with the title.
        let rim = Int(CoverGrid.rim)
        margins(widget, top: 8, sides: 40 - rim)
        for part in [head, rows, notice, empty, missing] {
            gtk_widget_set_margin_start(part, gint(rim))
            gtk_widget_set_margin_end(part, gint(rim))
        }
        fill(widget)

        observe {
            let ready = model.access == .ready
            gtk_widget_set_sensitive(add, ready ? 1 : 0)
            show(notice, model.access == .readOnly)
            show(missing, model.access == .missing)
            gtk_label_set_text(path.opaque, model.libraryFolder.path)
            show(self.grid.widget, model.access != .missing && !model.books.isEmpty)
            show(empty, model.access != .missing && model.books.isEmpty && model.importer.jobs.isEmpty)
            gtk_label_set_text(invitation.opaque, model.dropping ? "Drop to add" : "No books yet")
        }
        observe { self.showRows() }
    }

    /// One row per file being imported. Built again only when a row comes, goes or changes what it asks: progress alone
    /// redraws its bar, or a click on Replace could land on a button that's just been taken away.
    private func showRows() {
        let importer = model.importer
        // What needs an answer or went wrong comes first, then what's running.
        let jobs = importer.jobs.filter(\.needsYou) + importer.jobs.filter { !$0.needsYou }
        let now = jobs.map { job in
            let kind = switch job.state {
            case .waiting: "waiting"
            case .working: "working"
            case .asking: "asking"
            case .done: "done"
            case .failed(let why): "failed \(why)"
            }
            return "\(job.id) \(job.title ?? "") \(kind)"
        }.joined(separator: "\n") + Theme.palette.page.description
        guard now != rowsShown else { return }
        rowsShown = now
        clear(rows)
        show(rows, !jobs.isEmpty)
        gtk_widget_set_margin_bottom(rows, 12)
        if jobs.count(where: { $0.state == .asking }) > 1 {
            let all = button("Replace All", css: "pill small") { importer.replaceAll() }
            gtk_widget_set_halign(all, GTK_ALIGN_END)
            gtk_box_append(rows.to(GtkBox.self), all)
        }
        let list = stack(GTK_ORIENTATION_VERTICAL, 6, jobs.map(row))
        // More than four scroll, so a big drop can't push the books off the screen.
        guard jobs.count > 4 else { return gtk_box_append(rows.to(GtkBox.self), list) }
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(scroller.opaque, GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_child(scroller.opaque, list)
        gtk_widget_set_size_request(scroller, -1, 4 * 46)
        gtk_box_append(rows.to(GtkBox.self), scroller)
    }

    private func row(_ job: Importer.Job) -> Widget {
        let importer = model.importer
        let name = label(String((job.title ?? job.file.deletingPathExtension().lastPathComponent).prefix(300)), css: "title")
        gtk_label_set_ellipsize(name.opaque, PANGO_ELLIPSIZE_MIDDLE)
        var parts = [name, spacer()]
        switch job.state {
        case .waiting: parts.append(label("Waiting", css: "faint"))
        case .working:
            let progress = canvas { cr, w, h in
                let done = if case .working(let p) = importer.jobs.first(where: { $0.id == job.id })?.state { p } else { 1.0 }
                bar(cr, done, CGRect(x: 0, y: h / 2 - 2, width: w, height: 4), Ink(\.teal))
            }
            gtk_widget_set_size_request(progress, 160, 20)
            gtk_widget_set_valign(progress, GTK_ALIGN_CENTER)
            let watch = Watch()
            on(progress.raw, "destroy") { watch.on = false }
            observe(watch) {
                _ = importer.jobs
                gtk_widget_queue_draw(progress)
            }
            parts.append(progress)
        case .asking:
            parts += [
                label("Already in your library.", css: "subtext"), button("Replace", css: "pill small") { importer.replace(job.id) },
                button("Cancel", css: "pill small") { importer.cancel(job.id) },
            ]
        case .done: parts.append(label("Added", css: "teal"))
        case .failed(let why):
            let reason = label(why, css: "error")
            gtk_label_set_ellipsize(reason.opaque, PANGO_ELLIPSIZE_END)
            gtk_widget_set_tooltip_text(reason, why)
            parts += [reason, button("✕", css: "plain") { importer.dismiss(job.id) }]
        }
        return stack(GTK_ORIENTATION_HORIZONTAL, 12, parts, css: "panel row")
    }
}

/// The covers, one drawing each, as many to a row as fit.
final class CoverGrid {
    let widget: Widget
    private let model: AppModel
    private let scroller: Widget
    private let fixed: Widget
    private let ruler: Widget
    private var columns = GridColumns(width: 0)
    private var cells: [Widget] = []
    private var shown: [BookInfo] = []
    private var watch = Watch()
    /// Room around a cell for the ring and the lifted cover.
    static let rim = 12.0

    init(model: AppModel) {
        self.model = model
        fixed = gtk_fixed_new()
        scroller = gtk_scrolled_window_new()
        widget = gtk_overlay_new()
        // Never asks for more width than there is, so the window can shrink.
        gtk_scrolled_window_set_policy(scroller.opaque, GTK_POLICY_EXTERNAL, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_child(scroller.opaque, fixed)
        // Under the scroller, only to hear how wide it is.
        ruler = canvas { _, _, _ in }
        gtk_overlay_set_child(widget.opaque, ruler)
        gtk_overlay_add_overlay(widget.opaque, scroller)
        fill(widget)
        onResize(ruler) { [unowned self] w, _ in
            let next = GridColumns(width: w - 2 * Self.rim)
            guard next != columns else { return }
            columns = next
            model.columns = next.count
            // Not in the middle of GTK handing out sizes.
            DispatchQueue.main.async { MainActor.assumeIsolated { self.place() } }
        }
        observe { [unowned self] in
            _ = model.books
            _ = model.settings.theme
            // The window coming forward lists the library again. The same books keep their cells, or a click would land on nothing.
            if model.books != shown { build() }
            for cell in cells { gtk_widget_queue_draw(cell) }
        }
        observe { [unowned self] in
            _ = model.progress
            for cell in cells { gtk_widget_queue_draw(cell) }
        }
        observe { [unowned self] in
            let i = model.selected
            for cell in cells { gtk_widget_queue_draw(cell) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.reveal(i) } }
        }
    }

    private func build() {
        watch.on = false
        watch = Watch()
        for cell in cells { gtk_fixed_remove(fixed.to(GtkFixed.self), cell) }
        shown = model.books
        cells = model.books.indices.map(cell)
        for cell in cells { gtk_fixed_put(fixed.to(GtkFixed.self), cell, 0, 0) }
        place()
    }

    private func place() {
        for (i, cell) in cells.enumerated() {
            let at = columns.cover(i)
            gtk_fixed_move(fixed.to(GtkFixed.self), cell, at.minX, at.minY)
        }
    }

    /// The least scrolling that shows a whole cell.
    private func reveal(_ i: Int) {
        guard model.books.indices.contains(i), let adjustment = gtk_scrolled_window_get_vadjustment(scroller.opaque) else { return }
        let (top, bottom) = (columns.cover(i).minY, columns.cover(i).minY + GridColumns.cellHeight + 2 * Self.rim)
        let (at, page) = (gtk_adjustment_get_value(adjustment), gtk_adjustment_get_page_size(adjustment))
        if top < at { gtk_adjustment_set_value(adjustment, top) } else if bottom > at + page { gtk_adjustment_set_value(adjustment, bottom - page) }
    }

    private func cell(_ i: Int) -> Widget {
        let (model, book, rim) = (model, model.books[i], Self.rim)
        let slot = model.covers.slot(of: book.id)
        let cover = CGRect(x: rim, y: rim, width: GridColumns.cell, height: GridColumns.cell * 1.5)
        let w = canvas { cr, _, _ in
            let fraction = model.fraction(of: book)
            let text = progressLabel(fraction)
            if model.hovered == i {
                let near = cover.insetBy(dx: -cover.width * 0.015, dy: -cover.height * 0.015)
                shadow(cr, near.insetBy(dx: 6, dy: 6), radius: 6)
                drawCover(cr, slot.state, title: book.title, id: book.id, in: near)
            } else {
                drawCover(cr, slot.state, title: book.title, id: book.id, in: cover)
            }
            if model.selected == i { outline(cr, Ink(\.text), cover.insetBy(dx: -4, dy: -4), radius: 9, width: 2) }
            Words(String(book.title.prefix(300)), Ink(\.text), Typeface(family: Theme.serif, size: 14), width: cover.width, lines: 2).draw(cr, rim, cover.maxY + 8)
            let middle = cover.maxY + 60
            guard fraction > 0 else {
                let words = Words(text, Ink(\.faint), Typeface(size: 12))
                return words.draw(cr, rim, middle - words.size.height / 2)
            }
            let words = Words(text, Ink(\.subtext), Typeface(size: 12, evenDigits: true))
            words.draw(cr, cover.maxX - words.size.width, middle - words.size.height / 2)
            bar(cr, fraction, CGRect(x: rim, y: middle - 1.5, width: cover.width - words.size.width - 10, height: 3), Ink(\.red))
        }
        gtk_widget_set_size_request(w, gint(GridColumns.cell + 2 * rim), gint(GridColumns.cellHeight + 2 * rim))
        observe(watch) {
            _ = slot.state
            gtk_widget_queue_draw(w)
        }
        func on(_ x: Double, _ y: Double) -> Bool { CGRect(x: rim, y: rim, width: GridColumns.cell, height: GridColumns.cellHeight).contains(CGPoint(x: x, y: y)) }
        // On letting go: on a touchscreen a press may be the start of a scroll.
        onPress(w, "released") { _, x, y in if on(x, y) { model.openFromGrid(i) } }
        onPress(w, button: 3) { [unowned self] _, x, y in
            guard on(x, y) else { return }
            model.selected = i
            var (from, to) = (graphene_point_t(x: Float(x), y: Float(y)), graphene_point_t())
            _ = gtk_widget_compute_point(w, ruler, &from, &to)
            model.screens.window?.menu = showBookMenu(model, for: book, on: ruler, at: CGPoint(x: Double(to.x), y: Double(to.y)), instead: model.screens.window?.menu)
        }
        let motion = gtk_event_controller_motion_new()!
        func hover(_ now: Int?) {
            guard model.hovered != now else { return }
            model.hovered = now
            gtk_widget_queue_draw(w)
        }
        onAt(motion.raw, "motion") { x, y in hover(on(x, y) ? i : nil) }
        CGrid.onLeave(motion) { hover(nil) }
        gtk_widget_add_controller(w, motion)
        return w
    }
}

private enum CGrid {
    static func onLeave(_ motion: OpaquePointer, _ f: @escaping Act) { on(motion.raw, "leave", f) }
}
