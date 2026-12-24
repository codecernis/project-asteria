import CGtk
import Foundation
import PlayerCore

/// Word widths, one scalar at a time and remembered: a word is the sum of its letters, so the layout's
/// rects and the drawn text agree.
final class GlyphWidths {
    let face: Typeface
    private var table: [UInt32: Double] = [:]

    init(_ face: Typeface) {
        var face = face
        face.plain = true
        self.face = face
    }

    func measure(_ text: String) -> Double {
        text.unicodeScalars.reduce(0) { sum, scalar in
            if let known = table[scalar.value] { return sum + known }
            let width = Words(String(scalar), Ink(0), face).size.width
            table[scalar.value] = width
            return sum + width
        }
    }
}

/// The chapter as readable text, scrolled, with the current paragraph and word marked.
final class ZoomView {
    private(set) var widget: Widget!
    /// A click on (or nearest to) a word names a token.
    var onPick: ((Int) -> Void)?
    private(set) var layout: MinimapLayout?
    private(set) var offset: CGFloat = 0
    var needsDisplay = false {
        didSet {
            needsDisplay = false
            gtk_widget_queue_draw(widget)
        }
    }
    /// Set before it's shown, so the chapter is laid out and centred on the word at once.
    var frame = CGRect.zero { didSet { gtk_widget_set_size_request(widget, gint(frame.width), gint(frame.height)) } }

    private var widths = GlyphWidths(Theme.reading(17))
    private var face = Theme.face
    private var chapter: Chapter?
    private var shown = 0
    private var anchor = 0
    private static let corner = 14.0

    var current: Int {
        get { shown }
        set {
            shown = newValue
            anchor = resolvePause(newValue, in: chapter)
            needsDisplay = true
        }
    }

    init() {
        widget = canvas { [unowned self] in draw($0, $1, $2) }
        gtk_widget_set_halign(widget, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(widget, GTK_ALIGN_CENTER)
        g_object_ref_sink(gpointer(widget))
        onPress(widget) { [unowned self] _, x, y in
            if let layout { onPick?(layout.token(at: CGPoint(x: x, y: y + offset))) }
        }
        onScroll(widget, line: 78) { [unowned self] dy in
            offset = clamp(offset + dy)
            needsDisplay = true
        }
    }

    /// The current word's rects as drawn.
    var markRects: [CGRect] { (layout?.rects(ofToken: anchor) ?? []).map { $0.offsetBy(dx: 0, dy: -offset) } }

    func show(_ chapter: Chapter?, current: Int) {
        if face != Theme.face {
            face = Theme.face
            widths = GlyphWidths(Theme.reading(17))
        }
        self.chapter = chapter
        shown = current
        anchor = resolvePause(current, in: chapter)
        let widths = widths
        layout = chapter.map {
            MinimapLayout(chapter: $0, width: frame.width, metrics: .init(
                lineHeight: 26, barHeight: 22, space: 5, inset: 28, measure: { text in MainActor.assumeIsolated { widths.measure(text) } }))
        }
        // The current word in the middle, as far as the chapter's ends allow.
        offset = layout?.rects(ofToken: anchor).first.map { clamp($0.midY - frame.height / 2) } ?? 0
        needsDisplay = true
    }

    private func clamp(_ y: CGFloat) -> CGFloat { min(max(y, 0), max((layout?.height ?? 0) - frame.height, 0)).rounded() }

    private func draw(_ cr: OpaquePointer, _ w: Double, _ h: Double) {
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        cairo_save(cr)
        rounded(cr, all, Self.corner)
        cairo_clip(cr)
        paint(cr, Ink(\.mantle), all)
        if let layout, let chapter {
            let band = layout.band(ofToken: anchor)
            if !band.isEmpty { paint(cr, Ink(\.surface), band.insetBy(dx: 0, dy: -2).offsetBy(dx: 0, dy: -offset)) }
            words(cr, layout, chapter, h)
            fade(cr, w, h, layout)
        }
        cairo_restore(cr)
        outline(cr, Ink(\.surface), all, radius: Self.corner)
    }

    /// The text runs out softly where there's more of it, instead of through the middle of a line.
    private func fade(_ cr: OpaquePointer, _ w: Double, _ h: Double, _ layout: MinimapLayout) {
        let depth = 28.0
        func edge(_ from: Double, _ to: Double) {
            let gradient = cairo_pattern_create_linear(0, from, 0, to)
            let c = Theme.mantle
            let (r, g, b) = (Double(c >> 16 & 0xFF) / 255, Double(c >> 8 & 0xFF) / 255, Double(c & 0xFF) / 255)
            cairo_pattern_add_color_stop_rgba(gradient, 0, r, g, b, 1)
            cairo_pattern_add_color_stop_rgba(gradient, 1, r, g, b, 0)
            cairo_set_source(cr, gradient)
            cairo_rectangle(cr, 0, min(from, to), w, depth)
            cairo_fill(cr)
            cairo_pattern_destroy(gradient)
        }
        if offset > 0.5 { edge(0, depth) }
        if offset < layout.height - h - 0.5 { edge(h, h - depth) }
    }

    private func words(_ cr: OpaquePointer, _ layout: MinimapLayout, _ chapter: Chapter, _ h: Double) {
        let line = Words("x", Ink(0), widths.face)
        // Every word on one baseline, with the letters' height centred in the line.
        let baseline = (layout.metrics.barHeight - line.size.height) / 2 + line.baseline
        for i in layout.tokens(inLinesFrom: offset - 4, to: offset + h + 4) {
            let token = chapter.tokens[i]
            guard token.tag != .pause else { continue }
            let ink = i == anchor ? Ink(\.red) : token.tag == .card ? Ink(\.teal) : Ink(Theme.color(for: token.tag))
            for (n, rect) in layout.rects(ofToken: i).enumerated() {
                let top = rect.minY - offset
                guard top < h, top + rect.height > 0 else { continue }
                let parts = layout.text(ofToken: i, rect: n).split(separator: " ").map(String.init)
                let full = parts.reduce(0) { $0 + widths.measure($1) } + Double(max(parts.count - 1, 0)) * layout.metrics.space
                cairo_save(cr)
                cairo_translate(cr, rect.minX, top + baseline)
                // A word wider than its line is squeezed to fit rather than cut.
                cairo_scale(cr, min(rect.width / max(full, 1), 1), 1)
                var x = 0.0
                for part in parts {
                    let word = Words(part, ink, widths.face)
                    word.draw(cr, x, -word.baseline)
                    x += widths.measure(part) + layout.metrics.space
                }
                cairo_restore(cr)
            }
        }
    }
}
