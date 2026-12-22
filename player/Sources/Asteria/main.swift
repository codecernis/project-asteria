import AppKit
import PlayerCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model: AppModel
    private(set) var window: NSWindow!
    private var keys: KeyMonitor!
    /// The window's close already asked, so the quit it causes mustn't ask again.
    private var quitConfirmed = false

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
        window.appearance = Theme.appearance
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
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main
        ) { [model] _ in MainActor.assumeIsolated { model.screenSlept() } }
        SelfTest.run(self)
    }

    /// Asks before books added by hand are lost. Never during a self-test, which must not wait for a click.
    private func confirmQuit() -> Bool {
        if quitConfirmed { return true }
        guard !SelfTest.requested, let message = QuitCheck.warning(handAdded: model.importer.unfinishedByHand) else { return true }
        let alert = NSAlert()
        alert.messageText = "Quit Asteria?"
        alert.informativeText = message
        alert.addButton(withTitle: "Keep Importing")
        alert.addButton(withTitle: "Quit")
        return alert.runModal() == .alertSecondButtonReturn
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        confirmQuit() ? .terminateNow : .terminateCancel
    }

    /// Closing the book window quits the app, so it asks the same thing.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === window else { return true }
        quitConfirmed = confirmQuit()
        return quitConfirmed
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
    // Without these the usual keys do nothing in the chapter search.
    let edit = NSMenu(title: "Edit")
    for (title, action, key) in [
        ("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"), ("", nil, ""), ("Cut", #selector(NSText.cut(_:)), "x"),
        ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a"),
    ] as [(String, Selector?, String)] {
        if title.isEmpty { edit.addItem(.separator()) } else { edit.addItem(withTitle: title, action: action, keyEquivalent: key) }
    }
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
    for menu in [app, edit, view, window] {
        let item = NSMenuItem()
        item.submenu = menu
        main.addItem(item)
    }
    return main
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.mainMenu = makeMenu()
refuseUnsafeLaunch()
let (library, startProblem) = openLibrary()
// The move let go of the old home's lock, so this can take it if the move failed.
guard SingleInstance.claim(library.root) else {
    print("Asteria is already open on this library.")
    SingleInstance.showOther()
    exit(0)
}
let appModel = AppModel(library: library)
if let startProblem { appModel.problem = startProblem }
let delegate = AppDelegate(model: appModel)
app.delegate = delegate
app.run()
