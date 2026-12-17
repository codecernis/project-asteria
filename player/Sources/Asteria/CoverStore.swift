import AppKit
import ImageIO
import Observation

/// Covers decoded at the size they're drawn, off the main thread and one at a
/// time, as soon as the library is listed. Scrolling then only draws them.
final class CoverStore {
    /// One book's cover. Each is observed on its own, so a cover that lands
    /// redraws its own cell and no other.
    @Observable
    final class Slot {
        enum State { case unknown, none, ready(NSImage) }
        fileprivate(set) var state = State.unknown
        /// When the file drawn now was written; a replaced cover has a new date.
        @ObservationIgnored fileprivate var date: Date?
    }

    /// Display size in points; decoded at twice that for Retina.
    nonisolated static let size = CGSize(width: 150, height: 225)

    private var slots: [String: Slot] = [:]
    private var work: Task<Void, Never>?
    /// What a self-test counts to see each cover decoded once.
    private(set) var decodes = 0

    func slot(of id: String) -> Slot {
        if let slot = slots[id] { return slot }
        let slot = Slot()
        slots[id] = slot
        return slot
    }

    /// Bring the covers in line with these books, first book first. An old
    /// cover stays up until the new one is ready.
    func load(_ files: [(id: String, file: URL)]) {
        work?.cancel()
        let ids = Set(files.map(\.id))
        slots = slots.filter { ids.contains($0.key) }
        work = Task { [weak self] in
            for (id, file) in files {
                guard let self, !Task.isCancelled else { return }
                let slot = slot(of: id)
                let known = slot.date
                let found = await Task.detached(priority: .utility) { Self.read(file, unless: known) }.value
                if Task.isCancelled { return }
                switch found {
                case .same: break
                case .missing:
                    slot.date = nil
                    slot.state = .none
                case .new(let image, let date):
                    decodes += 1
                    slot.date = date
                    slot.state = .ready(image)
                }
            }
        }
    }

    private enum Found: Sendable { case same, missing, new(NSImage, Date) }

    nonisolated private static func read(_ file: URL, unless known: Date?) -> Found {
        guard let date = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date else { return .missing }
        if date == known { return .same }
        return decode(file).map { .new($0, date) } ?? .missing
    }

    nonisolated private static func decode(_ url: URL) -> NSImage? {
        let longest = max(size.width, size.height) * 2
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: longest, kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary)
        else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
    }
}
