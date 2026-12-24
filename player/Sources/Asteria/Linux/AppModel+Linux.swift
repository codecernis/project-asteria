import CGtk
import Foundation
import PlayerCore

typealias HostWindow = Widget

/// What the Linux screens keep on the model's behalf.
final class Screens {
    var window: Window?
    var settings: SettingsWindow?
    /// A question or a file dialog is open.
    var asking = false
    var choosing = false
    /// A self-test answers questions and dialogs itself: nobody's there to click.
    var answer: ((_ question: String) -> Bool)?
    var picks: (() -> [URL])?
}

/// Windows and dialogs.
extension AppModel {
    var mainWindow: Widget? { screens.window?.widget }
    var sheetIsUp: Bool { screens.asking || screens.choosing }
    var windowSize: CGSize? { screens.window?.inside }

    func leaveSearchField() { screens.window?.leaveSearch() }
    func dressWindows() { Style.apply() }
    func openFromGrid(_ i: Int) {
        guard books.indices.contains(i) else { return }
        hovered = nil
        open(books[i])
    }
    func closeToGrid() { close() }

    func openSettings() {
        if screens.settings == nil { screens.settings = SettingsWindow(model: self) }
        screens.settings?.present()
    }

    // MARK: Dialogs

    private func file(_ dialog: OpaquePointer, title: String, accept: String) {
        gtk_file_dialog_set_title(dialog, title)
        gtk_file_dialog_set_accept_label(dialog, accept)
        gtk_file_dialog_set_modal(dialog, 1)
    }

    /// Ctrl+O and the Import button.
    func chooseBooks() {
        guard screen == .library, access == .ready, !sheetIsUp, let mainWindow else { return }
        if let picks = screens.picks { return importer.add(picks()) }
        let dialog = gtk_file_dialog_new()!
        file(dialog, title: "Choose EPUB files to add to your library", accept: "Import")
        let filter = gtk_file_filter_new()!
        gtk_file_filter_set_name(filter, "EPUB books")
        gtk_file_filter_add_suffix(filter, "epub")
        let filters = g_list_store_new(gtk_file_filter_get_type())
        g_list_store_append(filters, gpointer(filter))
        gtk_file_dialog_set_filters(dialog, filters)
        screens.choosing = true
        answered({ callback, data in gtk_file_dialog_open_multiple(dialog, mainWindow.to(GtkWindow.self), nil, callback, data) }) { [self] result in
            screens.choosing = false
            defer { for object in [dialog.raw, filter.raw, gpointer(filters)] { g_object_unref(object) } }
            guard let list = gtk_file_dialog_open_multiple_finish(dialog, result, nil) else { return }
            let files = (0..<g_list_model_get_n_items(list)).compactMap { i -> URL? in
                guard let item = g_list_model_get_item(list, i) else { return nil }
                defer { g_object_unref(item) }
                return url(OpaquePointer(item))
            }
            g_object_unref(gpointer(list))
            importer.add(files)
        }
    }

    private func chooseFolder(title: String, accept: String, in window: HostWindow?, then: @escaping (URL) -> Void) {
        guard !sheetIsUp, let window = window ?? mainWindow else { return }
        if let picks = screens.picks { return picks().first.map(then) ?? () }
        let dialog = gtk_file_dialog_new()!
        file(dialog, title: title, accept: accept)
        screens.choosing = true
        answered({ callback, data in gtk_file_dialog_select_folder(dialog, window.to(GtkWindow.self), nil, callback, data) }) { [self] result in
            screens.choosing = false
            defer { g_object_unref(dialog.raw) }
            guard let folder = gtk_file_dialog_select_folder_finish(dialog, result, nil) else { return }
            defer { g_object_unref(gpointer(folder)) }
            if let url = url(folder) { then(url) }
        }
    }

    func chooseLibraryFolder(in window: HostWindow? = nil) {
        chooseFolder(title: "Choose the folder that holds your books", accept: "Use folder", in: window) { [self] in useLibraryFolder($0) }
    }

    func chooseWatchedFolder(in window: HostWindow? = nil, enabling: Bool = false) {
        chooseFolder(title: "Choose the folder to watch for new EPUBs", accept: "Watch folder", in: window ?? screens.settings?.widget) { [self] in
            useWatchedFolder($0, enabling: enabling)
        }
    }

    func ask(_ question: String, detail: String?, yes: String, then: @escaping () -> Void) {
        ask(question, detail: detail, yes: yes, no: "Cancel", then: then)
    }

    func ask(_ question: String, detail: String?, yes: String, no: String, then: @escaping () -> Void) {
        guard !sheetIsUp, let mainWindow else { return }
        if let answer = screens.answer { return answer(question) ? then() : () }
        let dialog = asteria_alert(String(question.prefix(600)))!
        if let detail { gtk_alert_dialog_set_detail(dialog, detail) }
        // GTK wants a list of C strings that ends in nothing.
        var names: [UnsafePointer<CChar>?] = [strdup(no), strdup(yes)].map { UnsafePointer($0) } + [nil]
        gtk_alert_dialog_set_buttons(dialog, &names)
        for name in names { free(UnsafeMutablePointer(mutating: name)) }
        gtk_alert_dialog_set_cancel_button(dialog, 0)
        gtk_alert_dialog_set_default_button(dialog, 0)
        screens.asking = true
        answered({ callback, data in gtk_alert_dialog_choose(dialog, mainWindow.to(GtkWindow.self), nil, callback, data) }) { [self] result in
            screens.asking = false
            defer { g_object_unref(dialog.raw) }
            if gtk_alert_dialog_choose_finish(dialog, result, nil) == 1 { then() }
        }
    }
}

/// The path of a file a dialog or a drop handed over.
func url(_ file: OpaquePointer) -> URL? {
    guard let path = g_file_get_path(file) else { return nil }
    defer { g_free(path) }
    // Linux allows names that aren't text at all, from old archives for one. Neither Swift nor the library can hold those.
    guard let name = String(validatingCString: path) else {
        model?.problem = "Rename that file and try again: its name has letters Asteria can't read."
        return nil
    }
    return URL(filePath: name)
}

private typealias Answer = @MainActor (OpaquePointer?) -> Void

/// Starts something that answers later, and hears its answer once.
private func answered(_ start: (GAsyncReadyCallback, gpointer) -> Void, _ f: @escaping Answer) {
    start({ _, result, data in
        nonisolated(unsafe) let result = result
        MainActor.assumeIsolated { Unmanaged<Held<Answer>>.fromOpaque(data!).takeRetainedValue().call(result) }
    }, Unmanaged.passRetained(Held(f)).toOpaque())
}

extension SingleInstance {
    /// The copy that's already open comes forward by itself: the desktop hands it this launch.
    static func showOther() {}
}
