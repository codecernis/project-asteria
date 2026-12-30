import CGtk
import Foundation
import PlayerCore

/// Draws one word, and runs the clock while reading. The same geometry as the Mac's.
final class WordView {
    private(set) var widget: Widget!
    var needsDisplay = false {
        didSet {
            needsDisplay = false
            gtk_widget_queue_draw(widget)
        }
    }
    var token: Token? { didSet { if token != oldValue { needsDisplay = true } } }
    /// Leaves the word out for a moment, between two that look the same.
    var blank = false { didSet { if blank != oldValue { needsDisplay = true } } }
    /// The lines and ticks that show where to look.
    var guides = true { didSet { if guides != oldValue { needsDisplay = true } } }
    /// A set size, for the sample in Settings. Otherwise the window decides.
    var fixedSize: CGFloat? { didSet { if fixedSize != oldValue { needsDisplay = true } } }
    /// The reader's chosen text size, on top of what suits the window.
    var textScale: CGFloat = 1 { didSet { if textScale != oldValue { needsDisplay = true } } }
    /// Called each frame with the time it will be on screen and its length.
    var onFrame: ((_ shownAt: Double, _ frame: Double) -> Void)?
    var running = false { didSet { if running != oldValue { running ? start() : stop() } } }
    private var tick: guint = 0
    private var xHeights: [String: Double] = [:]
    private var leans: [String: Double] = [:]

    init() {
        widget = canvas { [unowned self] in draw($0, $1, $2) }
        fill(widget)
        // It outlives the page it's on.
        g_object_ref_sink(gpointer(widget))
    }

    isolated deinit {
        running = false
        g_object_unref(gpointer(widget))
    }

    private func start() {
        tick = gtk_widget_add_tick_callback(widget, { _, clock, data in
            nonisolated(unsafe) let clock = clock!
            MainActor.assumeIsolated { Unmanaged<WordView>.fromOpaque(data!).takeUnretainedValue().step(clock) }
            return 1
        }, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    private func stop() {
        if tick != 0 { gtk_widget_remove_tick_callback(widget, tick) }
        tick = 0
    }

    private func step(_ clock: OpaquePointer) {
        let now = gdk_frame_clock_get_frame_time(clock)
        var (length, shown): (gint64, gint64) = (0, 0)
        gdk_frame_clock_get_refresh_info(clock, now, &length, &shown)
        if length <= 0 { length = 16_667 }
        // Not every desktop says when a frame will show; the next one is a fair guess.
        if shown <= 0 { shown = now + length }
        onFrame?(Double(shown) / 1e6, Double(length) / 1e6)
    }

    /// GTK draws a change made during a frame in that same frame.
    func flush() {}

    /// Where the guide lines start and how far they go, as shares of the width. The paused text starts there too.
    static let column = (start: 0.12, width: 0.76)
    static func fontSize(in size: CGSize, scale: CGFloat) -> CGFloat {
        (min(max(min(size.width / 13, size.height / 6.5), 32), 110) * scale).rounded()
    }

    private func xHeight(_ face: Typeface) -> Double {
        let key = "\(face.family) \(face.size)"
        if let known = xHeights[key] { return known }
        let height = Words("x", Ink(0), face).ink.height
        xHeights[key] = height
        return height
    }

    /// How far a letter's true middle is from the middle of the box Pango gives, which also holds its curves' control points.
    private func lean(_ letter: String, _ face: Typeface) -> Double {
        let key = "\(face.family) \(face.size) \(letter)"
        if let known = leans[key] { return known }
        let words = Words(letter, Ink(0), face)
        let lean = words.outlineMiddle.map { $0 - words.ink.midX } ?? 0
        leans[key] = lean
        return lean
    }

    /// For a self-test: draws the word off screen, many times its size, and finds the middle of the anchor letter's red ink.
    func measuredAnchor(_ w: Double, _ h: Double) -> Double? {
        let (sharpness, reach, across) = (16.0, 90.0, 70.0)
        let (columns, lines) = (Int(2 * across * sharpness), Int(2 * reach))
        let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, gint(columns), gint(lines))
        defer { cairo_surface_destroy(surface) }
        let cr = cairo_create(surface)!
        cairo_scale(cr, sharpness, 1)
        cairo_translate(cr, across - (w * 0.42).rounded(), reach - (h * 0.42).rounded())
        onlyAnchor = true
        draw(cr, w, h)
        onlyAnchor = false
        cairo_destroy(cr)
        cairo_surface_flush(surface)
        guard let bytes = cairo_image_surface_get_data(surface) else { return nil }
        let stride = Int(cairo_image_surface_get_stride(surface))
        func inked(_ x: Int) -> Bool { (0..<lines).contains { bytes[$0 * stride + x * 4 + 3] > 20 } }
        guard let left = (0..<columns).first(where: inked), let right = (0..<columns).last(where: inked) else { return nil }
        return Double(left + right + 1) / 2 / sharpness - across
    }
    private var onlyAnchor = false

    private func draw(_ cr: OpaquePointer, _ w: Double, _ h: Double) {
        if !onlyAnchor { paint(cr, Ink(\.base), CGRect(x: 0, y: 0, width: w, height: h)) }
        guard token?.tag != .card else { return }
        let size = fixedSize.map { ($0 * textScale).rounded() } ?? Self.fontSize(in: CGSize(width: w, height: h), scale: textScale)
        let (x, y) = ((w * 0.42).rounded(), (h * (fixedSize == nil ? 0.42 : 0.5)).rounded())
        if guides, !onlyAnchor {
            // Whole pixels, or the lines blur.
            let reach = (size * 1.05).rounded()
            let line = Ink(\.surface)
            for edge in [y - reach, y + reach] { paint(cr, line, CGRect(x: (w * Self.column.start).rounded(), y: edge, width: (w * Self.column.width).rounded(), height: 1)) }
            paint(cr, line, CGRect(x: x - 1, y: y - reach, width: 2, height: 12))
            paint(cr, line, CGRect(x: x - 1, y: y + reach - 12, width: 2, height: 12))
        }
        guard !blank, let token, !token.text.isEmpty else { return }
        var face = Theme.reading(size)
        face.apart = true
        let (text, ink) = (token.text, onlyAnchor ? Ink(0, 0) : Ink(Theme.color(for: token.tag)))
        guard let range = Range(token.anchorRange, in: text) else { return }
        let word = Words(
            [.init(text: String(text[..<range.lowerBound]), ink: ink), .init(text: String(text[range]), ink: Ink(\.red)),
             .init(text: String(text[range.upperBound...]), ink: ink)], face)
        // Centre on the ink of the letter as it stands in this word, not its advance: "i" and "W" then line up alike.
        let from = text.utf8.distance(from: text.startIndex, to: range.lowerBound)
        let letter = word.ink(ofBytes: from..<from + text[range].utf8.count)
        let anchor = letter.map { Double($0.midX) + lean(String(text[range]), face) } ?? word.x(ofByte: from)
        // Very long words shrink around the anchor, which stays where it is.
        let margin = 24.0
        let scale = max(min((x - margin) / max(anchor, 1), (w - x - margin) / max(word.size.width - anchor, 1), 1), 0.3)
        cairo_save(cr)
        cairo_translate(cr, x, y + xHeight(face) / 2 * scale)
        cairo_scale(cr, scale, scale)
        word.draw(cr, -anchor, -word.baseline)
        cairo_restore(cr)
    }
}
