import AppKit
import PlayerCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model: AppModel
    private(set) var window: NSWindow!
    private var keys: KeyMonitor!

    init(model: AppModel) { self.model = model }

    func applicationDidFinishLaunching(_: Notification) {
        Theme.registerBundledFonts()
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Asteria"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.base
        window.contentMinSize = NSSize(width: 640, height: 440)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = DropView(model: model)
        // A window that can't resize isn't tiled, so tests and films are always this size.
        if SelfTest.requested { window.styleMask.remove(.resizable) }
        window.center()
        if !SelfTest.requested { window.setFrameAutosaveName("main") }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()

        keys = KeyMonitor(model: model, window: window)
        keys.install()
        installLibrary(model, in: NSApp.mainMenu)
        SelfTest.run(self)
    }

    func applicationDidBecomeActive(_: Notification) {
        if model.screen == .library { model.reload() }
        model.watcher?.refresh()
    }

    /// The Settings window shouldn't keep the app alive once the book window is gone.
    func windowWillClose(_ note: Notification) {
        if (note.object as? NSWindow) === window { NSApp.terminate(nil) }
    }

    func applicationDidResignActive(_: Notification) { lostFocus() }
    func windowDidResignKey(_: Notification) { lostFocus() }
    private func lostFocus() {
        guard !model.ignoresFocus else { return }
        keys.forget()
        model.focusLost()
    }

    @objc func openSettings(_: Any?) { model.openSettings() }
    @objc func biggerText(_: Any?) { model.changeText(by: Settings.textStep) }
    @objc func smallerText(_: Any?) { model.changeText(by: -Settings.textStep) }
    func applicationWillTerminate(_: Notification) { model.save() }
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }
}

func makeMenu() -> NSMenu {
    let main = NSMenu()
    let app = NSMenu()
    app.addItem(withTitle: "About Asteria", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
    app.addItem(.separator())
    app.addItem(withTitle: "Settings…", action: #selector(AppDelegate.openSettings), keyEquivalent: ",")
    app.addItem(.separator())
    app.addItem(withTitle: "Hide Asteria", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(withTitle: "Quit Asteria", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let window = NSMenu(title: "Window")
    window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    window.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        .keyEquivalentModifierMask = [.command, .control]
    let view = NSMenu(title: "View")
    view.addItem(withTitle: "Bigger Text", action: #selector(AppDelegate.biggerText), keyEquivalent: "+")
    // Also ⌘=, which is the same key without Shift.
    view.addItem(withTitle: "Bigger Text", action: #selector(AppDelegate.biggerText), keyEquivalent: "=").isHidden = true
    view.addItem(withTitle: "Smaller Text", action: #selector(AppDelegate.smallerText), keyEquivalent: "-")
    for menu in [app, view, window] {
        let item = NSMenuItem()
        item.submenu = menu
        main.addItem(item)
    }
    return main
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.mainMenu = makeMenu()
/// Brings the old name's library across before anything opens a home. A failure leaves the old one in use for this
/// session; the old app still open ends the launch.
func openLibrary() -> (library: Library, problem: String?) {
    let env = ProcessInfo.processInfo.environment
    var migration: Migration
    let old: URL
    if env["ASTERIA_HOME"] != nil {
        // A home of its own is for tests: only scripts that name an old home as well want a move.
        guard let named = env["ASTERIA_OLD_HOME"] else { return (Library.standard, nil) }
        old = URL(filePath: named, directoryHint: .isDirectory)
        migration = Migration(from: old, to: Library.standard.root)
    } else {
        old = URL.applicationSupportDirectory.appending(path: "SpeedReader", directoryHint: .isDirectory)
        migration = Migration(from: old, to: Library.standard.root)
        migration.oldPreferences = "local.kyle.speed-reader"
    }
    switch migration.run() {
    case .alreadyDone, .nothingToMove, .moved:
        return (Library.standard, nil)
    case .oldAppOpen:
        let text = "Speed Reader is still open. Quit it, then open Asteria again."
        if env["ASTERIA_OLD_HOME"] != nil {
            print(text)
            fflush(stdout)
            exit(1)
        }
        let alert = NSAlert()
        alert.messageText = text
        NSApp.activate()
        alert.runModal()
        exit(0)
    case .failed(let why):
        FileHandle.standardError.write(Data("migration failed: \(why)\n".utf8))
        return (Library(root: old), "Couldn't move your library, so Asteria is using the old one. It will try again next time.")
    }
}

let (library, startProblem) = openLibrary()
// The move let go of the old home's lock, so this can take it if the move failed.
guard SingleInstance.claim(library.root) else {
    print("Asteria is already open on this library.")
    SingleInstance.showOther()
    exit(0)
}
let appModel = AppModel(library: library)
appModel.problem = startProblem
let delegate = AppDelegate(model: appModel)
app.delegate = delegate
app.run()
