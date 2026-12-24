import AppKit
import PlayerCore
import UniformTypeIdentifiers

typealias HostWindow = NSWindow

/// What the Mac's screens keep on the model's behalf.
final class Screens {
    weak var grid: ClickArea.ClickView?
    let flight = CoverFlight()
    var settingsWindow: NSWindow?
    /// The open panel or sheet, so a self-test can look at it and close it.
    var chooser: NSOpenPanel?
    var sheet: NSAlert?
    var fileActions: FileActions?
    /// A self-test swaps in a panel that answers without a person.
    var makePanel: () -> NSOpenPanel = { NSOpenPanel() }
}

/// The names the Mac's screens and self-tests know these by.
extension AppModel {
    var grid: ClickArea.ClickView? { get { screens.grid } set { screens.grid = newValue } }
    var flight: CoverFlight { screens.flight }
    var settingsWindow: NSWindow? { get { screens.settingsWindow } set { screens.settingsWindow = newValue } }
    var chooser: NSOpenPanel? { get { screens.chooser } set { screens.chooser = newValue } }
    var sheet: NSAlert? { get { screens.sheet } set { screens.sheet = newValue } }
    var fileActions: FileActions? { get { screens.fileActions } set { screens.fileActions = newValue } }
    var makePanel: () -> NSOpenPanel { get { screens.makePanel } set { screens.makePanel = newValue } }
}

/// Windows, panels and sheets.
extension AppModel {
    var mainWindow: NSWindow? { NSApp.windows.first { $0.contentView is DropView } }
    var sheetIsUp: Bool { mainWindow?.attachedSheet != nil }

    /// ⌘O and the Import button.
    func chooseBooks() {
        guard screen == .library, access == .ready, chooser == nil, let window = mainWindow else { return }
        let panel = makePanel()
        panel.allowedContentTypes = [.epub]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choose EPUB files to add to your library."
        panel.prompt = "Import"
        chooser = panel
        panel.beginSheetModal(for: window) { [self] result in
            chooser = nil
            if result == .OK { importer.add(panel.urls) }
        }
    }

    /// A sheet on `window`, the settings one when that's where it was asked for.
    func chooseLibraryFolder(in window: NSWindow? = nil) {
        guard chooser == nil, let window = window ?? mainWindow else { return }
        let panel = makePanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Use folder"
        panel.message = "Choose the folder that holds your books."
        chooser = panel
        panel.beginSheetModal(for: window) { [self] result in
            chooser = nil
            if result == .OK { useLibraryFolder(panel.urls.first) }
        }
    }

    // MARK: Sheets

    /// A sheet on the window, so reading isn't interrupted by a pop-up.
    func ask(_ question: String, detail: String?, yes: String, then: @escaping () -> Void) {
        guard let window = mainWindow, sheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = question
        if let detail { alert.informativeText = detail }
        alert.addButton(withTitle: yes).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        sheet = alert
        alert.beginSheetModal(for: window) { [self] answer in
            sheet = nil
            if answer == .alertFirstButtonReturn { then() }
        }
    }

    func chooseWatchedFolder(in window: NSWindow? = nil, enabling: Bool = false) {
        guard chooser == nil, let window = window ?? settingsWindow ?? mainWindow else { return }
        let panel = makePanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Watch folder"
        panel.message = "Choose the folder to watch for new EPUBs."
        chooser = panel
        panel.beginSheetModal(for: window) { [self] result in
            chooser = nil
            if result == .OK, let url = panel.urls.first { useWatchedFolder(url, enabling: enabling) }
        }
    }

    /// The book window's inside, for sizing the big page view.
    var windowSize: CGSize? { wordView.window?.contentView?.bounds.size }

    func leaveSearchField() { mainWindow?.makeFirstResponder(nil) }

    func dressWindows() {
        for window in [mainWindow, settingsWindow].compactMap(\.self) {
            window.appearance = Theme.appearance
            window.backgroundColor = Theme.base
        }
    }
}
