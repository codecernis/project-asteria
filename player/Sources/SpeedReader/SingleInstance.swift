import AppKit
import PlayerCore

/// Two copies on one library would overwrite each other's places: each keeps them in memory and saves the whole file.
enum SingleInstance {
    /// Held for as long as the app runs; the system lets go of it however the app ends.
    private static var lock: Int32 = -1

    /// Takes the library for this process. False if another copy has it.
    static func claim(_ home: URL) -> Bool {
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        // Closed in child processes, or an importer that outlives the app would keep it.
        let fd = open(home.appending(path: ".lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard fd >= 0 else { return true }  // can't tell; a home that can't be written to can't be overwritten either
        if flock(fd, LOCK_EX | LOCK_NB) == 0 {
            lock = fd
            return true
        }
        let taken = errno == EWOULDBLOCK
        close(fd)
        return !taken
    }

    /// Brings the copy that's already running to the front.
    static func showOther() {
        let me = ProcessInfo.processInfo.processIdentifier
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .first { $0.processIdentifier != me }?.activate()
    }
}
