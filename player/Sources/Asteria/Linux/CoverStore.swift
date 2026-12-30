import CGtk
import Foundation
import Observation
import PlayerCore

/// A decoded cover, ready to be drawn.
nonisolated final class CoverImage: @unchecked Sendable {
    let surface: OpaquePointer
    let size: CGSize

    /// Off the main thread: nothing here touches GTK.
    init?(_ file: URL, fitting most: Int) {
        guard let pixels = gdk_pixbuf_new_from_file_at_scale(file.path, gint(most), gint(most), 1, nil) else { return nil }
        defer { g_object_unref(gpointer(pixels)) }
        let (w, h) = (gdk_pixbuf_get_width(pixels), gdk_pixbuf_get_height(pixels))
        guard let made = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h), let cr = cairo_create(made) else { return nil }
        gdk_cairo_set_source_pixbuf(cr, pixels, 0, 0)
        cairo_paint(cr)
        cairo_destroy(cr)
        surface = made
        size = CGSize(width: Double(w), height: Double(h))
    }

    deinit { cairo_surface_destroy(surface) }
}

/// Covers decoded at the size they're drawn, off the main thread and one at a time, as soon as the library is listed.
final class CoverStore {
    /// One book's cover. Each is observed on its own, so a cover that lands redraws its own cell and no other.
    @Observable
    final class Slot {
        enum State { case unknown, none, ready(CoverImage) }
        fileprivate(set) var state = State.unknown
        /// When the file drawn now was written; a replaced cover has a new date.
        @ObservationIgnored fileprivate var date: Date?
    }

    private var slots: [String: Slot] = [:]
    private var work: Task<Void, Never>?

    func slot(of id: String) -> Slot {
        if let slot = slots[id] { return slot }
        let slot = Slot()
        slots[id] = slot
        return slot
    }

    /// Bring the covers in line with these books, first book first. An old cover stays up until the new one is ready.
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
                    slot.date = date
                    slot.state = .ready(image)
                }
            }
        }
    }

    private enum Found: Sendable { case same, missing, new(CoverImage, Date) }

    nonisolated private static func read(_ file: URL, unless known: Date?) -> Found {
        guard let date = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date else { return .missing }
        if date == known { return .same }
        // Twice the drawn size, for sharp screens.
        return CoverImage(file, fitting: 450).map { .new($0, date) } ?? .missing
    }
}

/// A cover by itself: the picture, or the title on a colour that's the same every time for a book.
func drawCover(_ cr: OpaquePointer, _ state: CoverStore.Slot.State, title: String, id: String, in r: CGRect, radius: Double = 6) {
    cairo_save(cr)
    rounded(cr, r, radius)
    cairo_clip(cr)
    switch state {
    case .unknown: paint(cr, Ink(\.mantle), r)
    case .ready(let image):
        // Fills the space, cut off evenly at the sides or at the top and bottom.
        let scale = max(r.width / image.size.width, r.height / image.size.height)
        cairo_translate(cr, r.midX - image.size.width * scale / 2, r.midY - image.size.height * scale / 2)
        cairo_scale(cr, scale, scale)
        cairo_set_source_surface(cr, image.surface, 0, 0)
        cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_GOOD)
        cairo_paint(cr)
    case .none:
        // A title can be as long as a book, and every word of it would be measured.
        let title = String(title.prefix(300))
        let colours: [KeyPath<Theme.Type, Int>] = [\.teal, \.lavender, \.title, \.error]
        paint(cr, Ink(colours[Int(stableHash(id) % UInt64(colours.count))]), r)
        let room = CGSize(width: r.width - 36 * r.width / 150, height: r.height - 36 * r.width / 150)
        for size in [22.0, 18, 15, 11] {
            let face = Typeface(family: Theme.serif, size: size * r.width / 150, weight: 600)
            let text = Words(title, Ink(\.base), face, width: room.width, centred: true)
            // Small enough that no word is broken in two.
            let widest = title.split(separator: " ").map { Words(String($0), Ink(0), face).size.width }.max() ?? 0
            guard text.size.height <= room.height && widest <= room.width || size == 11 else { continue }
            text.draw(cr, r.minX + (r.width - room.width) / 2, r.midY - min(text.size.height, room.height) / 2)
            break
        }
    }
    cairo_restore(cr)
    // A hairline, so a dark cover still has an edge.
    outline(cr, Ink(\.text, 0.12), r, radius: radius)
}
