import Foundation

/// What the watched folder has been through, without any file events or timers:
/// which files are new, and when a copy has finished.
public struct WatchState: Sendable {
    /// File name to "size-mtime" for files already handled.
    public private(set) var seen: [String: String]
    /// The first look at each file that isn't seen yet, and when it was.
    private var waiting: [String: (signature: String, at: Double)] = [:]
    /// Seconds two looks must be apart to count.
    private let gap: Double

    public init(seen: [String: String], gap: Double = 1) {
        self.seen = seen
        self.gap = gap
    }

    public var isWaiting: Bool { !waiting.isEmpty }

    /// What a look would pick up, so a caller that can't hand files over knows whether to try again.
    public func unseen(_ listing: [String: String]) -> [String] {
        listing.filter { seen[$0.key] != $0.value }.keys.sorted()
    }

    /// Returns the files whose size and time are what they were a `gap` ago: the copy has stopped.
    /// A look sooner than that proves nothing, so it changes nothing.
    /// Names no longer there are dropped, so `seen` can't grow for ever.
    public mutating func look(_ listing: [String: String], at now: Double = 0) -> [String] {
        seen = seen.filter { listing[$0.key] != nil }
        var ready: [String] = []
        var next: [String: (signature: String, at: Double)] = [:]
        for name in unseen(listing) {
            let signature = listing[name] ?? ""
            if let before = waiting[name], before.signature == signature {
                if now - before.at >= gap { ready.append(name) } else { next[name] = before }
            } else {
                next[name] = (signature, now)
            }
        }
        waiting = next
        for name in ready { seen[name] = listing[name] }
        return ready
    }

    /// Everything there now counts as handled.
    public mutating func adopt(_ listing: [String: String]) {
        seen = listing
        waiting = [:]
    }

    /// The top level only: `.epub` in any case, no hidden files, no folders. nil if it can't be read.
    public static func scan(_ folder: URL) -> [String: String]? {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard
            let urls = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)
        else { return nil }
        var found: [String: String] = [:]
        for url in urls where url.pathExtension.lowercased() == "epub" {
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true,
                let size = v.fileSize, let time = v.contentModificationDate
            else { continue }
            found[url.lastPathComponent] = "\(size)-\(Int(time.timeIntervalSince1970 * 1000))"
        }
        return found
    }
}
