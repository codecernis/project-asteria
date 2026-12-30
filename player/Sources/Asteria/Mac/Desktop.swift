import AppKit

/// What the shared code asks of the system. `Linux/Desktop.swift` answers the same names.
enum Desktop {
    /// Seconds on the clock the display link uses.
    static func now() -> Double { CACurrentMediaTime() }

    /// Also while a menu is open or a window is being resized.
    static func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated { action() } }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    static func hidePointer() { NSCursor.setHiddenUntilMouseMoves(true) }

    static func stayAwake() -> NSObjectProtocol {
        ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Reading")
    }

    static func letSleep(_ token: NSObjectProtocol) { ProcessInfo.processInfo.endActivity(token) }

    /// Returns where it went.
    nonisolated static func trash(_ file: URL) throws -> URL? {
        var landed: NSURL?
        try FileManager.default.trashItem(at: file, resultingItemURL: &landed)
        return landed as URL?
    }
}

/// Says when a folder's contents change, or that the folder itself is gone.
final class FolderEvents {
    private let source: DispatchSourceFileSystemObject

    /// The descriptor stays open only while the source lives; the cancel handler closes it.
    init?(_ folder: URL, _ changed: @escaping (_ gone: Bool) -> Void) {
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename, .revoke], queue: .main)
        source.setEventHandler { [weak source] in
            guard let source else { return }
            changed(!source.data.isDisjoint(with: [.delete, .rename, .revoke]))
        }
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    func cancel() { source.cancel() }
}

extension SingleInstance {
    /// Brings the copy that's already running to the front.
    static func showOther() {
        let me = ProcessInfo.processInfo.processIdentifier
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .first { $0.processIdentifier != me }?.activate()
    }
}
