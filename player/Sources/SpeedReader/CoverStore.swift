import AppKit
import ImageIO
import Observation

/// Covers decoded at the size they're drawn, off the main thread, and kept in an `NSCache`.
/// Views ask for an image and get nil until it lands; `loaded` changing redraws them.
@Observable
final class CoverStore {
    /// Display size in points; decoded at twice that for Retina.
    nonisolated static let size = CGSize(width: 150, height: 225)

    private(set) var loaded = 0
    @ObservationIgnored private let cache = NSCache<NSString, NSImage>()
    @ObservationIgnored private var loading: Set<String> = []
    /// What a self-test counts to see the cache work.
    @ObservationIgnored private(set) var decodes = 0

    /// A replaced cover has a new modification date, so it has a new key.
    private func key(_ url: URL) -> String {
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return "\(url.path)@\(date.timeIntervalSince1970)"
    }

    func image(at url: URL) -> NSImage? {
        _ = loaded  // so a view that asked redraws when this lands
        let key = key(url)
        if let hit = cache.object(forKey: key as NSString) { return hit }
        guard loading.insert(key).inserted else { return nil }
        Task {
            let image = await Task.detached { Self.decode(url) }.value
            loading.remove(key)
            decodes += 1
            if let image { cache.setObject(image, forKey: key as NSString) }
            loaded += 1
        }
        return nil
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
