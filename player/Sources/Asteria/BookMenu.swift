import AppKit
import PlayerCore

/// Every closure menu item points here, so a menu built on the spot needs no target class of its own.
final class MenuFire: NSObject {
    static let shared = MenuFire()
    @objc func fire(_ item: NSMenuItem) { (item.representedObject as? () -> Void)?() }
}

func actionItem(_ title: String, key: String = "", run: @escaping () -> Void) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: #selector(MenuFire.fire), keyEquivalent: key)
    item.target = MenuFire.shared
    item.representedObject = run
    return item
}

extension AppModel {
    /// Built when the cover is right-clicked: an `NSMenu` can show a tooltip on a disabled item, and SwiftUI's can't.
    func menu(for book: BookInfo) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let source = book.source.map { URL(filePath: $0) }
        let there = source.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let whyNot = source == nil ? "Import this book again to link its EPUB." : "The original EPUB has moved."
        let started = fraction(of: book) > 0
        let writable = access == .ready

        let openWith = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
        if there, let source {
            openWith.submenu = openWithMenu(for: source)
        } else {
            openWith.isEnabled = false
            openWith.toolTip = whyNot
        }
        menu.addItem(openWith)
        menu.addItem(.separator())

        let notStarted = "You haven't started this book."
        for (title, action) in [("Reset Chapter Progress", { self.resetChapter(book) }), ("Reset Book Progress…", { self.confirmReset(book) })] {
            let item = actionItem(title, run: action)
            item.isEnabled = started
            item.toolTip = started ? nil : notStarted
            menu.addItem(item)
        }
        menu.addItem(.separator())

        // Without the original, Re-import asks for the file.
        let reimport = actionItem(there ? "Re-import" : "Re-import…") { self.reimport(book) }
        reimport.isEnabled = writable
        reimport.toolTip = writable ? nil : "The library folder is read-only."
        menu.addItem(reimport)
        menu.addItem(.separator())

        let delete = actionItem("Delete…") { self.confirmDelete(book) }
        delete.isEnabled = writable
        delete.toolTip = writable ? nil : "The library folder is read-only."
        menu.addItem(delete)
        return menu
    }

    /// The apps that open `.epub`, the default first, then Reveal in Finder.
    private func openWithMenu(for file: URL) -> NSMenu {
        let menu = NSMenu()
        let workspace = NSWorkspace.shared
        let standard = workspace.urlForApplication(toOpen: file)
        let apps = workspace.urlsForApplications(toOpen: file)
            .sorted { ($0 == standard ? 0 : 1, $0.lastPathComponent) < ($1 == standard ? 0 : 1, $1.lastPathComponent) }
        for app in apps {
            let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
            let item = actionItem(app == standard ? "\(name) (default)" : name) {
                workspace.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            }
            let icon = workspace.icon(forFile: app.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
        }
        if !apps.isEmpty { menu.addItem(.separator()) }
        menu.addItem(actionItem("Reveal in Finder") { workspace.activateFileViewerSelecting([file]) })
        return menu
    }
}

/// The File menu. Its items check the screen they're on, so ⌘O and ⌘⌫ do nothing where they don't belong.
final class FileActions: NSObject, NSMenuItemValidation {
    private unowned let model: AppModel

    init(model: AppModel) { self.model = model }

    @objc func importBooks() { model.chooseBooks() }

    @objc func deleteBook() {
        if let book = model.targetBook { model.confirmDelete(book) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if model.sheetIsUp || model.chooser != nil { return false }
        switch item.action {
        case #selector(importBooks): return model.screen == .library && model.access == .ready
        // In the chapter search ⌘⌫ clears what's typed.
        case #selector(deleteBook): return !model.chapterListVisible && model.targetBook != nil && model.access == .ready
        default: return true
        }
    }

    /// Goes between the app menu and Window.
    func install(in main: NSMenu) {
        let menu = NSMenu(title: "File")
        for (title, action, key) in [("Import…", #selector(importBooks), "o"), ("Delete Book…", #selector(deleteBook), "\u{8}")] {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            item.keyEquivalentModifierMask = [.command]
        }
        let item = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        item.submenu = menu
        main.insertItem(item, at: min(1, main.items.count))
    }
}

/// Hooks the library into the app at launch: the File menu, imports, and ending them on quit.
func installLibrary(_ model: AppModel, in menu: NSMenu?) {
    if let menu {
        model.fileActions = FileActions(model: model)
        model.fileActions?.install(in: menu)
    }
    model.startLibrary()
    NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { model.importer.stopAll() }
    }
}
