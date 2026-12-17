import AppKit
import PlayerCore

// Named Migration* so scripts/rebrand leaves the old names in it alone.

/// A launch that is only a test or a measurement must never move the real library: without a home of its own it
/// stops, and an old home named without a new one is a mistake.
func refuseUnsafeLaunch() {
    guard Migration.refusesLaunch(environment: ProcessInfo.processInfo.environment, arguments: CommandLine.arguments) else { return }
    FileHandle.standardError.write(Data("This launch needs ASTERIA_HOME set to a folder of its own.\n".utf8))
    exit(2)
}

private let oldBundleID = "local.kyle.speed-reader"

/// Brings the old name's library across before anything opens a home. A failure leaves the old one in use for this
/// session; the old app still open ends the launch.
func openLibrary() -> (library: Library, problem: String?) {
    let env = ProcessInfo.processInfo.environment
    var migration: Migration
    let old: URL
    let real = env["ASTERIA_HOME"] == nil
    if !real {
        // A home of its own is for tests: only scripts that name an old home as well want a move.
        guard let named = env["ASTERIA_OLD_HOME"] else { return (Library.standard, nil) }
        old = URL(filePath: named, directoryHint: .isDirectory)
        migration = Migration(from: old, to: Library.standard.root)
    } else {
        old = URL.applicationSupportDirectory.appending(path: "SpeedReader", directoryHint: .isDirectory)
        migration = Migration(from: old, to: Library.standard.root)
        migration.oldPreferences = oldBundleID
        // The old app counts as open whether or not it ever made a lock: v1.1 didn't.
        if !NSRunningApplication.runningApplications(withBundleIdentifier: oldBundleID).isEmpty { stopForOldApp() }
    }
    switch migration.run() {
    case .alreadyDone, .nothingToMove, .moved:
        return (Library.standard, nil)
    case .oldAppOpen:
        // Held, and no old app running: another Asteria has it.
        if real && NSRunningApplication.runningApplications(withBundleIdentifier: oldBundleID).isEmpty {
            print("Asteria is already open.")
            SingleInstance.showOther()
            exit(0)
        }
        stopForOldApp()
    case .failed(let why):
        FileHandle.standardError.write(Data("migration failed: \(why)\n".utf8))
        // Another copy may have finished the move while this one tried.
        if FileManager.default.fileExists(atPath: Library.standard.root.appending(path: Migration.marker).path) {
            return (Library.standard, nil)
        }
        return (Library(root: old), "Couldn't move your library, so Asteria is using the old one. It will try again next time.")
    }
}

/// The old app is open, so nothing is moved.
private func stopForOldApp() -> Never {
    let text = "Speed Reader is still open. Quit it, then open Asteria again."
    if ProcessInfo.processInfo.environment["ASTERIA_OLD_HOME"] != nil {
        print(text)
        fflush(stdout)
        exit(1)
    }
    let alert = NSAlert()
    alert.messageText = text
    NSApp.activate()
    alert.runModal()
    exit(0)
}
