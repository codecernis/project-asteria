import CGtk
import Foundation
import PlayerCore

/// The book window: a title bar in the page's colour, and the library or the reader under it.
final class Window {
    let model: AppModel
    let widget: Widget
    let keys: Keys
    private let content: Widget
    private let library: LibraryPage
    private let reader: ReaderPage
    var menu: Widget?
    var menuIsUp: Bool { menu.map { gtk_widget_get_visible($0) != 0 } ?? false }

    /// The window without its title bar.
    var inside: CGSize { CGSize(width: Double(gtk_widget_get_width(content)), height: Double(gtk_widget_get_height(content))) }

    init(model: AppModel, app: UnsafeMutablePointer<GtkApplication>) {
        self.model = model
        keys = Keys(model: model)
        widget = gtk_application_window_new(app)
        content = gtk_overlay_new()
        library = LibraryPage(model: model)
        reader = ReaderPage(model: model)
        style(widget, "asteria")
        let window = widget.to(GtkWindow.self)
        gtk_window_set_title(window, "Asteria")
        gtk_window_set_icon_name(window, appID)

        let bar = gtk_header_bar_new()!
        let name = label("", css: "bar-name")
        gtk_label_set_ellipsize(name.opaque, PANGO_ELLIPSIZE_END)
        gtk_header_bar_set_title_widget(bar.opaque, name)
        gtk_window_set_titlebar(window, bar)

        let pages = stack(GTK_ORIENTATION_HORIZONTAL, 0, [library.widget, reader.widget])
        fill(content)
        gtk_overlay_set_child(content.opaque, pages)
        // The window can be as small as on the Mac, whatever its pages would like.
        gtk_widget_set_size_request(content, 640, 440)
        gtk_window_set_child(window, content)
        // Something always has the keyboard, and it's never a button: Space must not press one.
        gtk_widget_set_focusable(content, 1)

        let rim = passive(canvas { cr, w, h in
            outline(cr, Ink(\.teal), CGRect(x: 10, y: 4, width: w - 20, height: h - 14), radius: 12, width: 2)
        })
        gtk_overlay_add_overlay(content.opaque, rim)

        let problemText = label("", wraps: true)
        let pill = gtk_button_new()!
        style(pill, "problem")
        gtk_widget_set_focusable(pill, 0)
        gtk_label_set_max_width_chars(problemText.opaque, 70)
        gtk_button_set_child(pill.to(GtkButton.self), stack(GTK_ORIENTATION_HORIZONTAL, 10, [problemText, label("✕")]))
        gtk_widget_set_halign(pill, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(pill, GTK_ALIGN_END)
        margins(pill, bottom: 24, sides: 24)
        on(pill.raw, "clicked") { model.problem = nil }
        gtk_overlay_add_overlay(content.opaque, pill)

        observe { [library, reader] in
            let reading = model.screen == .reader
            show(library.widget, !reading)
            show(reader.widget, reading)
            gtk_label_set_text(name.opaque, reading ? model.chapterTitle : "Asteria")
            gtk_widget_remove_css_class(name, reading ? "bar-name" : "bar-chapter")
            gtk_widget_add_css_class(name, reading ? "bar-chapter" : "bar-name")
            gtk_widget_set_opacity(name, reading ? model.chromeOpacity : 1)
        }
        observe { show(rim, model.dropping) }
        observe {
            show(pill, model.problem != nil)
            if let problem = model.problem { gtk_label_set_text(problemText.opaque, problem) }
        }

        keys.shortcut = { [unowned self] in shortcut($0) }
        onKeys(widget, down: { [keys] in keys.down($0, $1, $2) }, up: { [keys] _, code, _ in
            keys.up(code)
            return false
        })
        takeDrops()
        showPointerWhenMoved()
        Desktop.window = widget
        restoreSize()
    }

    func present() {
        gtk_window_present(widget.to(GtkWindow.self))
        if !model.chapterListVisible { gtk_widget_grab_focus(content) }
    }
    func leaveSearch() { gtk_widget_grab_focus(content) }
    var isActive: Bool { gtk_window_is_active(widget.to(GtkWindow.self)) != 0 }

    private func shortcut(_ value: UInt32) -> Bool {
        guard !model.sheetIsUp else { return false }
        switch value {
        case 0x6F: model.chooseBooks()  // o
        case 0xFF08, 0xFFFF:  // Backspace, Delete
            // In the chapter search they belong to what's typed.
            guard !model.chapterListVisible, model.access == .ready, let book = model.targetBook else { return false }
            model.confirmDelete(book)
        case 0x2C: model.openSettings()  // ,
        case 0x2B, 0x3D, 0xFFAB: model.changeText(by: Settings.textStep)  // + = and the number pad's
        case 0x2D, 0xFFAD: model.changeText(by: -Settings.textStep)
        case 0x77, 0x71: gtk_window_close(widget.to(GtkWindow.self))  // w, q
        case 0x66:  // f
            let window = widget.to(GtkWindow.self)
            gtk_window_is_fullscreen(window) != 0 ? gtk_window_unfullscreen(window) : gtk_window_fullscreen(window)
        case 0x6D: gtk_window_minimize(widget.to(GtkWindow.self))  // m
        default: return false
        }
        return true
    }

    // MARK: Files dropped on the library

    private func takeDrops() {
        let target = gtk_drop_target_new(gdk_file_list_get_type(), GDK_ACTION_COPY)!
        typealias Over = @MainActor () -> Bool
        typealias Dropped = @MainActor ([URL]) -> Bool
        let over: Over = { [model] in
            // A drop while reading would pull the eye off the page.
            guard model.screen == .library else { return false }
            model.dropping = true
            return true
        }
        let entered: @convention(c) (gpointer?, Double, Double, gpointer?) -> GdkDragAction = { _, _, _, d in
            MainActor.assumeIsolated { held(d, Over.self)() } ? GDK_ACTION_COPY : GdkDragAction(rawValue: 0)
        }
        g_signal_connect_data(target.raw, "enter", unsafeBitCast(entered, to: GCallback.self), Unmanaged.passRetained(Held(over)).toOpaque(), nil, GConnectFlags(rawValue: 0))
        on(target.raw, "leave") { [model] in model.dropping = false }
        let take: Dropped = { [model] files in
            model.dropping = false
            guard model.screen == .library, !files.isEmpty else { return false }
            model.importer.add(files)
            return true
        }
        let dropped: @convention(c) (gpointer?, UnsafePointer<GValue>?, Double, Double, gpointer?) -> gboolean = { _, value, _, _, d in
            nonisolated(unsafe) let list = OpaquePointer(g_value_get_boxed(value))
            return MainActor.assumeIsolated {
                var files: [URL] = []
                let all = gdk_file_list_get_files(list)
                var next = all
                while let node = next {
                    if let file = node.pointee.data, let path = url(OpaquePointer(file)) { files.append(path) }
                    next = node.pointee.next
                }
                g_slist_free(all)
                return held(d, Dropped.self)(files)
            } ? 1 : 0
        }
        g_signal_connect_data(target.raw, "drop", unsafeBitCast(dropped, to: GCallback.self), Unmanaged.passRetained(Held(take)).toOpaque(), nil, GConnectFlags(rawValue: 0))
        gtk_widget_add_controller(widget, target)
    }

    // MARK: The pointer

    /// Reading hides it; only a real move brings it back, not the redraw under a still one.
    private func showPointerWhenMoved() {
        let motion = gtk_event_controller_motion_new()!
        var last = CGPoint(x: -1, y: -1)
        onAt(motion.raw, "motion") { [widget] x, y in
            // From where it last counted as moved, so a slow hand adds up.
            guard abs(x - last.x) + abs(y - last.y) > 1 else { return }
            last = CGPoint(x: x, y: y)
            gtk_widget_set_cursor(widget, nil)
        }
        gtk_widget_add_controller(widget, motion)
    }

    // MARK: Size

    private var sizeFile: URL { model.library.root.appending(path: "window-size") }

    private func restoreSize() {
        let window = widget.to(GtkWindow.self)
        let saved = (try? String(contentsOf: sizeFile, encoding: .utf8))?.split(separator: " ").compactMap { Int32($0) } ?? []
        let fits = saved.count == 3 && (640...10_000).contains(saved[0]) && (440...10_000).contains(saved[1])
        gtk_window_set_default_size(window, fits ? saved[0] : 960, fits ? saved[1] : 640)
        if fits, saved[2] == 1 { gtk_window_maximize(window) }
    }

    func saveSize() {
        var (w, h): (gint, gint) = (0, 0)
        let window = widget.to(GtkWindow.self)
        gtk_window_get_default_size(window, &w, &h)
        try? "\(w) \(h) \(gtk_window_is_maximized(window))".write(to: sizeFile, atomically: true, encoding: .utf8)
    }
}
