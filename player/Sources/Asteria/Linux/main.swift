import CGtk
import Foundation
import PlayerCore

let appID = "io.github.codecernis.Asteria"
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "--cover" { exit(Cover.run(Array(arguments.dropFirst()))) }
if arguments.first == "--version" {
    // The installer's question too: an answer means everything the app is made of could be loaded.
    let beside = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().appending(path: "version")
    print("Asteria \(beside.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "(not packed)")")
    exit(0)
}
let home = ProcessInfo.processInfo.environment["ASTERIA_HOME"]
// A test must never touch the real library.
if SelfTest.requested, home == nil {
    FileHandle.standardError.write(Data("This launch needs ASTERIA_HOME set to a folder of its own.\n".utf8))
    exit(2)
}

Theme.registerBundledFonts()
Desktop.runMainQueue()
g_set_prgname(appID)
g_set_application_name("Asteria")
// A second launch is handed to the first, which comes forward. Not with a home of its own, which is for tests.
let app = gtk_application_new(appID, home == nil ? GApplicationFlags(rawValue: 0) : G_APPLICATION_NON_UNIQUE)!
Desktop.app = app
var model: AppModel?

func openWindow() {
    if let window = model?.screens.window { return window.present() }
    Theme.learnSystemFont()
    let library = Library.standard
    guard SingleInstance.claim(library.root) else {
        print("Asteria is already open on this library.")
        exit(0)
    }
    let made = AppModel(library: library)
    model = made
    let window = Window(model: made, app: app)
    made.screens.window = window
    made.dressWindows()
    var leaving = false
    onAsk(window.widget.raw, "close-request") {
        if !leaving, !SelfTest.requested, let warning = QuitCheck.warning(handAdded: made.importer.unfinishedByHand) {
            made.ask("Quit Asteria?", detail: warning, yes: "Quit", no: "Keep Importing") {
                leaving = true
                quit()
            }
            return true
        }
        quit()
        return true
    }
    onNotify(window.widget.raw, "is-active") {
        if window.isActive {
            if made.screen == .library { made.reload() }
            made.watcher?.refresh()
        } else if !made.ignoresFocus {
            window.keys.forget()
            made.focusLost()
        }
    }
    // Out of sight: another workspace, minimised, or the screen's off.
    onNotify(window.widget.raw, "suspended") { if gtk_window_is_suspended(window.widget.to(GtkWindow.self)) != 0 { made.screenSlept() } }
    window.present()
    made.startLibrary()
    SelfTest.run(made)
}

/// Saves the place and takes the importer along: nothing outlives the app.
func quit() {
    model?.save()
    model?.screens.window?.saveSize()
    model?.importer.stopAll()
    g_application_quit(app.raw.assumingMemoryBound(to: GApplication.self))
}

on(app.raw, "activate") { openWindow() }
// Logging out, or a test that's done with it.
for signal in [SIGTERM, SIGINT, SIGHUP] {
    g_unix_signal_add(signal, { _ in
        MainActor.assumeIsolated { quit() }
        return 0
    }, nil)
}
exit(g_application_run(app.raw.assumingMemoryBound(to: GApplication.self), 0, nil))
