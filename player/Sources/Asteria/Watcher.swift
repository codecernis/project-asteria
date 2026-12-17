import Foundation
import PlayerCore

/// Watches one folder for new EPUBs and hands each over once. It knows nothing of the
/// app: the owner says what to do with files and where to keep `seen`.
final class Watcher {
    let folder: URL
    /// Whether files can be taken now. If not they stay unseen, and the next scan asks again.
    var canHandOver: () -> Bool = { true }
    /// After every look: whether the folder could be read.
    var onFolder: ((Bool) -> Void)?
    /// Seconds between the two looks that must agree.
    private let interval = 1.0

    private var state: WatchState
    var seen: [String: String] { state.seen }
    private let onNew: ([URL]) -> Void
    private let onSeen: ([String: String]) -> Void
    private var source: DispatchSourceFileSystemObject?
    private var checking = false
    /// An event came while a look was running; look once more when it ends.
    private var again = false
    private var adopting = false
    private var stopped = false
    private var timer: DispatchWorkItem?

    init(folder: URL, seen: [String: String], onNew: @escaping ([URL]) -> Void, onSeen: @escaping ([String: String]) -> Void) {
        self.folder = folder
        state = WatchState(seen: seen, gap: interval)
        self.onNew = onNew
        self.onSeen = onSeen
    }

    /// `adopt` marks what is there as seen, for a folder just switched on or chosen.
    func start(adopt: Bool = false) {
        adopting = adopt
        listen()
        scan()
    }

    func stop() {
        stopped = true
        timer?.cancel()
        source?.cancel()
        source = nil
    }

    /// The app came forward: the folder may have been deleted and made again, so listen afresh.
    func refresh() {
        guard !stopped else { return }
        listen()
        scan()
    }

    /// The descriptor stays open only while the source lives; the cancel handler closes it.
    private func listen() {
        source?.cancel()
        source = nil
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .delete, .rename, .revoke], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            // A deleted or moved folder leaves this descriptor pointing at nothing.
            if source.data.contains(.delete) || source.data.contains(.rename) || source.data.contains(.revoke) { self.source = nil; source.cancel() }
            scan()
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    /// The file checks run off the main thread; an event while one runs asks for another after it.
    func scan() {
        guard !stopped else { return }
        guard !checking else {
            again = true
            return
        }
        checking = true
        let folder = folder
        DispatchQueue.global(qos: .utility).async {
            let listing = WatchState.scan(folder)
            DispatchQueue.main.async { MainActor.assumeIsolated { self.checked(listing) } }
        }
    }

    private func checked(_ listing: [String: String]?) {
        checking = false
        guard !stopped else { return }
        onFolder?(listing != nil)
        if let listing {
            if adopting {
                adopting = false
                state.adopt(listing)
                onSeen(state.seen)
            } else if canHandOver() {
                let before = state.seen
                // Handed over first, so the owner knows which of the seen files aren't finished with.
                let ready = state.look(listing, at: ProcessInfo.processInfo.systemUptime)
                if !ready.isEmpty { onNew(ready.map { folder.appending(path: $0) }) }
                if state.seen != before { onSeen(state.seen) }
            } else if !state.unseen(listing).isEmpty {
                later(5)
            }
            if state.isWaiting { later(interval) }
        }
        if again {
            again = false
            scan()
        }
    }

    private func later(_ seconds: Double) {
        timer?.cancel()
        let item = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.scan() } }
        timer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }
}
