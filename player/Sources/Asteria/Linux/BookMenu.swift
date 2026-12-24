import CGtk
import Foundation
import PlayerCore

/// The menu on a cover. Built by hand because GTK's own menus can't say why an item is greyed out.
func showBookMenu(_ model: AppModel, for book: BookInfo, on page: Widget, at point: CGPoint, instead old: Widget?) -> Widget {
    if let old { gtk_popover_popdown(old.to(GtkPopover.self)) }
    let menu = gtk_popover_new()!
    let pages = gtk_stack_new()!
    let source = book.source.map { URL(filePath: $0) }
    let there = source.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    let started = model.fraction(of: book) > 0
    let writable = model.access == .ready

    func item(_ title: String, enabled: Bool = true, why: String? = nil, closes: Bool = true, _ act: @escaping Act) -> Widget {
        let b = button(title, css: "item") {
            if closes { gtk_popover_popdown(menu.to(GtkPopover.self)) }
            act()
        }
        gtk_widget_set_halign(gtk_button_get_child(b.to(GtkButton.self)), GTK_ALIGN_START)
        gtk_widget_set_sensitive(b, enabled ? 1 : 0)
        if !enabled { gtk_widget_set_tooltip_text(b, why) }
        return b
    }
    func line() -> Widget {
        let l = stack(GTK_ORIENTATION_HORIZONTAL, css: "line")
        margins(l, top: 4, bottom: 4, sides: 6)
        return l
    }

    let first = stack(GTK_ORIENTATION_VERTICAL, 0, [
        item("Open With  ›", enabled: there, why: source == nil ? "Import this book again to link its EPUB." : "The original EPUB has moved.", closes: false) {
            gtk_stack_set_visible_child_name(pages.opaque, "apps")
            gtk_popover_present(menu.to(GtkPopover.self))
        },
        line(),
        item("Reset Chapter Progress", enabled: started, why: "You haven't started this book.") { model.resetChapter(book) },
        item("Reset Book Progress…", enabled: started, why: "You haven't started this book.") { model.confirmReset(book) },
        line(),
        // Without the original, Re-import asks for the file.
        item(there ? "Re-import" : "Re-import…", enabled: writable, why: "The library folder is read-only.") { model.reimport(book) },
        line(),
        item("Delete…", enabled: writable, why: "The library folder is read-only.") { model.confirmDelete(book) },
    ])
    _ = gtk_stack_add_named(pages.opaque, first, "first")
    if there, let source {
        var items = [item("‹  Back", closes: false) { gtk_stack_set_visible_child_name(pages.opaque, "first") }, line()]
        let apps = epubApps()
        for (name, app) in apps {
            items.append(item(name) {
                let file = g_file_new_for_path(source.path)
                let files = g_list_append(nil, gpointer(file))
                g_app_info_launch(app, files, nil, nil)
                g_list_free(files)
                g_object_unref(gpointer(file))
            })
        }
        if !apps.isEmpty { items.append(line()) }
        items.append(item("Show in Files") { Desktop.reveal(source) })
        _ = gtk_stack_add_named(pages.opaque, stack(GTK_ORIENTATION_VERTICAL, 0, items), "apps")
    }
    gtk_stack_set_hhomogeneous(pages.opaque, 0)
    gtk_stack_set_vhomogeneous(pages.opaque, 0)
    gtk_popover_set_child(menu.to(GtkPopover.self), pages)
    gtk_popover_set_has_arrow(menu.to(GtkPopover.self), 0)
    gtk_widget_set_halign(menu, GTK_ALIGN_START)
    var spot = GdkRectangle(x: gint(point.x), y: gint(point.y), width: 1, height: 1)
    gtk_popover_set_pointing_to(menu.to(GtkPopover.self), &spot)
    // On the page rather than the cell: a cell goes when the library is listed again, and would take an open menu with it.
    gtk_widget_set_parent(menu, page)
    // Forgotten as it closes: it's destroyed right after, and nothing may ask it anything then.
    on(menu.raw, "closed") {
        if model.screens.window?.menu == menu { model.screens.window?.menu = nil }
        DispatchQueue.main.async { MainActor.assumeIsolated { if gtk_widget_get_parent(menu) != nil { gtk_widget_unparent(menu) } } }
    }
    gtk_popover_popup(menu.to(GtkPopover.self))
    return menu
}

/// The apps that open EPUBs, the usual one first.
private func epubApps() -> [(String, OpaquePointer)] {
    let kind = "application/epub+zip"
    let standard = g_app_info_get_default_for_type(kind, 0)
    var out: [(String, OpaquePointer)] = []
    let all = g_app_info_get_all_for_type(kind)
    var next = all
    while let node = next {
        if let app = node.pointee.data {
            let info = OpaquePointer(app)
            let isStandard = standard.map { g_app_info_equal(info, $0) != 0 } ?? false
            let name = String(cString: g_app_info_get_display_name(info))
            out.insert((isStandard ? "\(name) (default)" : name, info), at: isStandard ? 0 : out.count)
        }
        next = node.pointee.next
    }
    g_list_free(all)
    return out
}
