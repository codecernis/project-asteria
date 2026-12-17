import AppKit
import PlayerCore

// Named Migration* so scripts/rebrand leaves the old names in it alone.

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
