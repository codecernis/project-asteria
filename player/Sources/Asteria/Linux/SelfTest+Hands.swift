import CGtk
import Foundation
import PlayerCore

/// The self-tests that click, drag and answer dialogs, all through the screen's own mouse and keyboard.
extension SelfTest {
    // MARK: Finding things

    static func all(under root: Widget) -> [Widget] {
        var out = [root]
        var next = gtk_widget_get_first_child(root)
        while let child = next {
            out += all(under: child)
            next = gtk_widget_get_next_sibling(child)
        }
        return out
    }

    private static func text(_ w: Widget) -> String? {
        if g_type_check_instance_is_a(w.to(GTypeInstance.self), gtk_label_get_type()) != 0 { return String(cString: gtk_label_get_text(w.opaque)) }
        return nil
    }

    /// The label that says this, if it can be seen.
    static func find(_ words: String, in root: Widget) -> Widget? { all(under: root).first { gtk_widget_get_mapped($0) != 0 && text($0) == words } }

    private static var settingsAt: CGPoint?

    /// The middle of a widget on the screen. Windows sit in the corner here: nothing moves them.
    static func middle(_ w: Widget, _ at: CGPoint? = nil) -> CGPoint {
        let native = gtk_widget_get_native(w)!
        let point = at ?? CGPoint(x: Double(gtk_widget_get_width(w)) / 2, y: Double(gtk_widget_get_height(w)) / 2)
        var (from, to) = (graphene_point_t(x: Float(point.x), y: Float(point.y)), graphene_point_t())
        _ = gtk_widget_compute_point(w, UnsafeMutableRawPointer(native).assumingMemoryBound(to: GtkWidget.self), &from, &to)
        var (x, y) = (0.0, 0.0)
        gtk_native_get_surface_transform(native, &x, &y)
        // Wayland's desktop centres a window that belongs to another.
        let window = UnsafeMutableRawPointer(native).assumingMemoryBound(to: GtkWidget.self)
        if onWayland, window == model?.screens.settings?.widget {
            // Once: it stays where it opened when it grows.
            if settingsAt == nil { settingsAt = CGPoint(x: (1200 - Double(gtk_widget_get_width(window))) / 2, y: (800 - Double(gtk_widget_get_height(window))) / 2) }
            (x, y) = (settingsAt!.x, settingsAt!.y)
        }
        return CGPoint(x: (Double(to.x) + x) * Double(scale), y: (Double(to.y) + y) * Double(scale))
    }

    static func click(_ p: CGPoint, _ button: Int = 1) async {
        await shell("xdotool", "mousemove", "\(Int(p.x))", "\(Int(p.y))")
        await rest(0.1)
        await shell("xdotool", "click", "\(button)")
        await rest(0.2)
    }

    static func click(_ words: String, in root: Widget) async -> Bool {
        guard let w = find(words, in: root) else { return false }
        await click(middle(w))
        return true
    }

    /// The control at the end of a settings row.
    private static func control(_ title: String, in root: Widget) -> Widget? {
        find(title, in: root).flatMap { gtk_widget_get_parent($0) }.flatMap { gtk_widget_get_parent($0) }.flatMap { gtk_widget_get_last_child($0) }
    }

    static func frontWindow(_ name: String) async {
        if onWayland { return await rest(0.4) }
        let id = await shell("xdotool", "search", "--name", name).split(separator: "\n").last.map(String.init) ?? ""
        await shell("xdotool", "windowraise", id, "windowfocus", "--sync", id)
        await rest(0.2)
    }

    // MARK: The minimap, the page and the cover menu

    static func mouse(_ model: AppModel) async {
        await focus(model)
        _ = await one(model)
        let cell = CGPoint(x: 100 * scale, y: 220 * scale)
        await click(cell)
        guard let reader = model.reader else { return check("a click opens the book", false) }
        check("a click opens the book", true)
        for _ in 0..<30 { reader.step(by: 1) }
        model.refresh()
        await press("space")
        let before = reader.index
        let map = model.minimapView
        await click(middle(map.widget, CGPoint(x: 50, y: 150)))
        check("a click on the minimap goes there and pauses", reader.index > before + 60 && !model.playing, "\(before) to \(reader.index)")
        check("and saves the place", model.progress.places[reader.book.id]?.position == reader.position)
        let top = middle(map.widget, CGPoint(x: 50, y: 20))
        await shell("xdotool", "mousedown", "1", "mousemove", "\(Int(top.x))", "\(Int(top.y))")
        await rest(0.2)
        check("a drag on it follows", reader.index < 60, "\(reader.index)")
        await shell("xdotool", "mouseup", "1")

        await focus(model)
        await shell("xdotool", "keydown", "m")
        _ = await until(1.5) { model.zoomVisible }
        await rest(0.2)
        let zoom = model.zoomView
        guard let wanted = zoom.layout.flatMap({ layout in (0..<reader.chapter.tokens.count).first { i in
            layout.rects(ofToken: i).first.map { $0.minY - zoom.offset > 200 && $0.minX > 200 && $0.width > 30 } ?? false } }),
            let spot = zoom.layout?.rects(ofToken: wanted).first
        else { return check("the page has words", false) }
        await click(middle(zoom.widget, CGPoint(x: spot.midX, y: spot.midY - zoom.offset)))
        check("a click on the page picks that word", reader.index == wanted, "\(reader.index), wanted \(wanted)")
        let was = zoom.offset
        await shell("xdotool", "click", "5", "click", "5")
        await rest(0.2)
        check("the wheel scrolls the page", zoom.offset > was)
        await shell("xdotool", "keyup", "m")
        check("let go, it stays paused there", await until(1) { !model.zoomVisible } && !model.playing && reader.index == wanted)

        await press("t")
        await click(CGPoint(x: 30 * scale, y: 300 * scale))
        check("a click outside closes the chapters", !model.chapterListVisible)
        await press("Escape")
        check("the book has been started", model.fraction(of: model.books[0]) > 0)

        func menu(_ item: String) async -> Bool {
            await click(cell, 3)
            guard let menu = model.screens.window?.menu, model.screens.window!.menuIsUp, let label = find(item, in: menu) else { return false }
            // A menu is a window of its own, wherever GTK put it.
            var (x, y): (gint, gint) = (0, 0)
            let surface = gtk_native_get_surface(gtk_widget_get_native(menu))
            (x, y) = (gdk_popup_get_position_x(surface), gdk_popup_get_position_y(surface))
            let p = middle(label)
            await click(CGPoint(x: p.x + Double(Int(x) * scale), y: p.y + Double(Int(y) * scale)))
            return true
        }
        check("the menu has Reset Chapter Progress", await menu("Reset Chapter Progress"))
        check("which goes back to the chapter's start", model.progress.places[model.books[0].id]?.position.chapter == 0 && model.fraction(of: model.books[0]) == 0)
        reader.jump(to: 200)
        model.progress.places[model.books[0].id] = .init(position: reader.position, fraction: 0.3, updated: .now, wpm: 325)
        model.screens.answer = { $0.contains("Go back to the start") }
        check("Reset Book Progress asks", await menu("Reset Book Progress…"))
        check("and goes back to the first word, at the same speed", model.fraction(of: model.books[0]) == 0 && model.progress.places[model.books[0].id]?.wpm == 325)
        check("the menu has Re-import", await menu("Re-import"))
        check("which imports it again without asking", await until(15) { model.importer.jobs.contains { $0.state == .done } })
        _ = await until(6) { model.importer.jobs.isEmpty }
        check("Open With lists the places it can go", await menu("Open With  ›"))
        await rest(0.3)
        check("with Show in Files", model.screens.window?.menu.flatMap { find("Show in Files", in: $0) } != nil)
        await shot("open-with")
        await press("Escape")
        check("Esc closes the menu and nothing else", model.screens.window?.menuIsUp == false && model.screen == .library)
        await press("Return")
        check("and the keys work again", model.screen == .reader)
    }

    // MARK: Real dialogs, and files dragged in

    static func dialogs(_ model: AppModel) async {
        await focus(model)
        await press("ctrl+o")
        check("Ctrl+O opens the file window", await until(3) { model.screens.choosing })
        await rest(1)
        await frontWindow("Choose EPUB")
        await shot("choose")
        await shell("xdotool", "type", "/linux/test/little.epub")
        await rest(0.5)
        // The first Return finds the file, the second takes it.
        await press("Return")
        await rest(0.5)
        if model.screens.choosing { await press("Return") }
        check("a picked file is imported", await until(20) { model.books.count == 1 })
        _ = await until(6) { model.importer.jobs.isEmpty }
        await focus(model)
        await press("Delete")
        check("Delete asks for real", await until(2) { model.screens.asking })
        await rest(0.5)
        await shot("ask-delete")
        await press("Escape")
        check("Esc is Cancel", await until(2) { !model.screens.asking } && model.books.count == 1)

        // A second window to drag from, as a file manager would.
        let from = gtk_window_new()!
        gtk_window_set_title(from.to(GtkWindow.self), "Files")
        let thing = label("a book")
        gtk_window_set_child(from.to(GtkWindow.self), thing)
        gtk_window_set_default_size(from.to(GtkWindow.self), 200, 120)
        gtk_window_set_decorated(from.to(GtkWindow.self), 0)
        let copy = URL(filePath: home!).appending(path: "dragged book.epub")
        try? FileManager.default.copyItem(at: URL(filePath: "/linux/test/little.epub"), to: copy)
        let source = gtk_drag_source_new()!
        let uris = Data("\(copy.absoluteString)\r\n".utf8)
        let bytes = uris.withUnsafeBytes { g_bytes_new($0.baseAddress, gsize($0.count)) }
        gtk_drag_source_set_content(source, gdk_content_provider_new_for_bytes("text/uri-list", bytes))
        gtk_widget_add_controller(thing, source)
        gtk_window_present(from.to(GtkWindow.self))
        _ = await until(2) { gtk_widget_get_mapped(thing) != 0 }
        await frontWindow("^Files$")
        let start = middle(thing)
        await shell("xdotool", "mousemove", "\(Int(start.x))", "\(Int(start.y))", "mousedown", "1")
        for step in 1...12 {
            await shell("xdotool", "mousemove", "\(Int(start.x) + step * 40)", "\(Int(start.y) + step * 25)")
            await rest(0.04)
        }
        check("a file held over the window shows the rim", await until(2) { model.dropping })
        await shot("dropping")
        await shell("xdotool", "mouseup", "1")
        check("dropped, it's asked about, as the book is there already", await until(15) { model.importer.jobs.first?.state == .asking }, "\(model.importer.jobs.map(\.state))")
        check("the rim goes", !model.dropping)
        gtk_window_destroy(from.to(GtkWindow.self))
        await rest(0.3)
        await focus(model)
        await shot("asking")
        check("a click on Replace", await click("Replace", in: model.mainWindow!))
        check("puts the new one in", await until(15) { model.importer.jobs.contains { $0.state == .done } })
    }

    // MARK: Settings, each by its own control

    static func settings(_ model: AppModel) async {
        await focus(model)
        _ = await one(model)
        await press("ctrl+comma")
        _ = await until(2) { model.screens.settings != nil }
        await rest(0.4)
        guard let window = model.screens.settings?.widget else { return check("Settings opens", false) }
        await frontWindow("Asteria Settings")
        func saved() -> PlayerCore.Settings { Library(root: URL(filePath: home!)).settings() }
        func toggle(_ title: String, _ value: @escaping (PlayerCore.Settings) -> Bool) async {
            let was = value(model.settings)
            if let w = control(title, in: window) { await click(middle(w)) }
            check(title, value(model.settings) != was && value(saved()) != was)
        }
        func pick(_ name: String, _ so: (PlayerCore.Settings) -> Bool) async {
            let there = await click(name, in: window)
            check("picks \(name)", there && so(model.settings) && so(saved()))
        }
        await toggle("Start slowly after a pause") { $0.rampUp }
        await pick("Short") { $0.pauses == .short }
        await pick("Until Space") { $0.cards == .wait }
        await toggle("Stop at the end of each chapter") { $0.stopsAtChapterEnd }
        await pick("10 min") { $0.idleMinutes == 10 }
        await pick("+") { $0.defaultWpm == 325 }
        _ = await click("Appearance", in: window)
        await rest(0.3)
        await pick("Rounded") { $0.font == .rounded }
        await pick("+") { $0.textScale > 1.05 }
        await toggle("Show guide lines") { $0.guides }
        await toggle("Show the keys while paused") { $0.keyHints }
        await toggle("Only the word while reading") { $0.wordOnly }
        let map = model.minimapVisible
        if let w = control("Show the minimap", in: window) { await click(middle(w)) }
        check("Show the minimap", model.minimapVisible != map)
        // Third of four small pages, under their panel's top edge.
        if let label = find("Typeface", in: window), let row = gtk_widget_get_parent(gtk_widget_get_parent(label)), let panel = gtk_widget_get_parent(row),
            let themes = gtk_widget_get_first_child(panel) {
            await click(middle(themes, CGPoint(x: Double(gtk_widget_get_width(themes)) * 0.875, y: 30)))
        }
        check("a click on Paper", model.settings.theme == .paper && Theme.palette == Palette.named(.paper))
        await rest(0.3)
        await shot("settings-paper")
        _ = await click("Library", in: window)
        await rest(0.3)

        // The watched folder, from the switch to a book.
        let folder = URL(filePath: home!).appending(path: "watched")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: folder.appending(path: "old.epub"))
        try? FileManager.default.copyItem(at: URL(filePath: "/linux/test/little.epub"), to: folder.appending(path: "old.epub"))
        model.screens.picks = { [folder] }
        if let w = control("Watched folder", in: window) ?? find("Watched folder", in: window).flatMap({ gtk_widget_get_parent($0) }).flatMap({ gtk_widget_get_last_child($0) }) {
            await click(middle(w))
        }
        if !model.settings.watching, let w = find("Watched folder", in: window).flatMap({ gtk_widget_get_parent($0) }).flatMap({ gtk_widget_get_last_child($0) }) {
            await click(middle(w))
        }
        check("the switch asks for a folder and turns on", model.settings.watching && model.settings.watchFolder == folder.path)
        await rest(2.5)
        check("what's there already isn't new", model.importer.jobs.isEmpty)
        try? FileManager.default.copyItem(at: URL(filePath: "/linux/test/little.epub"), to: folder.appending(path: "new.epub"))
        check("a new file is picked up", await until(12) { model.importer.jobs.first?.file.lastPathComponent == "new.epub" })
        _ = await until(10) { model.importer.jobs.first?.state == .asking }
        for job in model.importer.jobs { model.importer.cancel(job.id) }
        try? FileManager.default.moveItem(at: folder, to: URL(filePath: home!).appending(path: "elsewhere"))
        check("a folder that goes away is said so", await until(8) { model.watchMissing })
        check("in Settings too", await until(2) { find("This folder can't be found.", in: window) != nil })
        await press("Escape")
        check("Esc closes Settings", await until(2) { gtk_widget_get_visible(window) == 0 })
        model.openFromGrid(0)
        await rest(0.3)
        let builds = model.screens.settings!.builds
        for _ in 0..<3 {
            model.reader?.step(by: 1)
            model.save()
            await rest(0.1)
        }
        check("closed, it does nothing while a place is saved", model.screens.settings!.builds == builds)
    }
}
