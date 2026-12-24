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
    /// Self-tests listen here: where the anchor letter's centre was drawn, and the word's scale.
    var onDraw: ((_ scale: Double) -> Void)?
    var running = false { didSet { if running != oldValue { running ? start() : stop() } } }
    private var tick: guint = 0
    private var xHeights: [String: Double] = [:]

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

    private func draw(_ cr: OpaquePointer, _ w: Double, _ h: Double) {
        paint(cr, Ink(\.base), CGRect(x: 0, y: 0, width: w, height: h))
        guard token?.tag != .card else { return }
        let size = fixedSize.map { ($0 * textScale).rounded() } ?? Self.fontSize(in: CGSize(width: w, height: h), scale: textScale)
        let (x, y) = ((w * 0.42).rounded(), (h * (fixedSize == nil ? 0.42 : 0.5)).rounded())
        if guides {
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
        let (text, ink) = (token.text, Ink(Theme.color(for: token.tag)))
        guard let range = Range(token.anchorRange, in: text) else { return }
        let word = Words(
            [.init(text: String(text[..<range.lowerBound]), ink: ink), .init(text: String(text[range]), ink: Ink(\.red)),
             .init(text: String(text[range.upperBound...]), ink: ink)], face)
        // Centre on the ink of the letter, not its advance: "i" and "W" then line up alike.
        let letter = Words(String(text[range]), ink, face).ink
        let start = word.x(ofByte: text.utf8.distance(from: text.startIndex, to: range.lowerBound))
        let anchor = letter.width > 0 ? start + letter.midX : start
        // Very long words shrink around the anchor, which stays where it is.
        let margin = 24.0
        let scale = max(min((x - margin) / max(anchor, 1), (w - x - margin) / max(word.size.width - anchor, 1), 1), 0.3)
        cairo_save(cr)
        cairo_translate(cr, x, y + xHeight(face) / 2 * scale)
        cairo_scale(cr, scale, scale)
        word.draw(cr, -anchor, -word.baseline)
        cairo_restore(cr)
        onDraw?(scale)
    }
}
