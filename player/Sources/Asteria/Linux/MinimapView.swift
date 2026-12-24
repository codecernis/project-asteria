import CGtk
import Foundation
import PlayerCore

/// Pauses have no bars, so they borrow the nearest earlier word (or the first one).
func resolvePause(_ token: Int, in chapter: Chapter?) -> Int {
    guard let tokens = chapter?.tokens, tokens.indices.contains(token), tokens[token].tag == .pause else { return token }
    return tokens[...token].lastIndex { $0.tag != .pause } ?? tokens.firstIndex { $0.tag != .pause } ?? token
}

/// The whole chapter shrunk to bars, with the current paragraph and word marked.
final class MinimapView {
    static let width = 110.0
    private(set) var widget: Widget!
    /// A click or drag on the strip names a token.
    var onPick: ((Int) -> Void)?
    /// The button came up, so the place can be saved.
    var onRelease: (() -> Void)?
    private(set) var layout: MinimapLayout?
    private(set) var offset: CGFloat = 0
    private var chapter: Chapter?
    private var shown = 0
    /// What the band and mark follow: `shown`, or the word before it while resting on a pause.
    private var anchor = 0
    /// The button is down: the strip stays put so the word under the pointer is the one picked.
    private var dragging = false
    private var height: CGFloat = 0
    /// The bars in view, drawn once for each place the strip has scrolled to.
    private var picture: OpaquePointer?
    /// Times the bars were drawn; the tests read it to prove a new word is cheap.
    private(set) var pictures = 0

    var current: Int {
        get { shown }
        set {
            guard newValue != shown else { return }
            shown = newValue
            let next = resolvePause(newValue, in: chapter)
            guard next != anchor else { return }
            anchor = next
            if !dragging { scrollToCurrent() }
            gtk_widget_queue_draw(widget)
        }
    }

    init() {
        widget = canvas { [unowned self] in draw($0, $1, $2) }
        gtk_widget_set_size_request(widget, gint(Self.width), -1)
        gtk_widget_set_vexpand(widget, 1)
        g_object_ref_sink(gpointer(widget))
        onResize(widget) { [unowned self] _, h in
            height = h
            scrollToCurrent()
            forget()
        }
        let drag = gtk_gesture_drag_new()!
        var from = CGPoint.zero
        onAt(drag.raw, "drag-begin") { [unowned self] x, y in
            dragging = true
            from = CGPoint(x: x, y: y)
            pick(from)
        }
        onAt(drag.raw, "drag-update") { [unowned self] dx, dy in pick(CGPoint(x: from.x + dx, y: from.y + dy)) }
        onAt(drag.raw, "drag-end") { [unowned self] _, _ in
            dragging = false
            scrollToCurrent()
            gtk_widget_queue_draw(widget)
            onRelease?()
        }
        gtk_widget_add_controller(widget, drag)
        // Hiding the strip in the middle of a drag loses its end, which would leave it unable to scroll.
        on(widget.raw, "unmap") { [unowned self] in dragging = false }
    }

    func show(_ chapter: Chapter?, current: Int) {
        self.chapter = chapter
        shown = current
        anchor = resolvePause(current, in: chapter)
        offset = 0
        layout = chapter.map { MinimapLayout(chapter: $0, width: Self.width) }
        scrollToCurrent()
        forget()
    }

    /// The colours changed.
    func restyle() { forget() }

    private func forget() {
        if let picture { cairo_surface_destroy(picture) }
        picture = nil
        gtk_widget_queue_draw(widget)
    }

    private func pick(_ point: CGPoint) {
        guard let layout else { return }
        onPick?(layout.token(at: CGPoint(x: point.x, y: point.y + offset)))
    }

    private func scrollToCurrent() {
        let before = offset
        if let layout {
            guard let y = layout.rects(ofToken: anchor).first?.midY else { return }
            // Whole pixels: the picture is only ever copied, never stretched.
            offset = MinimapLayout.scroll(from: offset, toShow: y, viewHeight: height, contentHeight: layout.height).rounded()
        } else {
            offset = 0
        }
        if offset != before { forget() }
    }

    /// The mark: the token's bar grown by 1 px, and at least 4 px wide. A status window is marked on its first line only,
    /// or it would be one red block.
    var markRects: [CGRect] {
        (layout?.rects(ofToken: anchor) ?? []).prefix(1).map {
            var r = $0.insetBy(dx: -1, dy: -1)
            if r.width < 4 { r = r.insetBy(dx: (r.width - 4) / 2, dy: 0) }
            return r.offsetBy(dx: 0, dy: -offset)
        }
    }

    private func bars(_ layout: MinimapLayout, _ chapter: Chapter, _ h: Double) -> OpaquePointer {
        let scale = Double(gtk_widget_get_scale_factor(widget))
        let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, gint(Self.width * scale), gint(max(h, 1) * scale))!
        cairo_surface_set_device_scale(surface, scale, scale)
        let cr = cairo_create(surface)!
        var groups: [(KeyPath<Theme.Type, Int>, [CGRect])] = [(\.teal, []), (\.lavender, []), (\.title, []), (\.subtext, [])]
        for i in layout.tokens(inLinesFrom: offset, to: offset + h) {
            let group =
                switch chapter.tokens[i].tag {
                case .system, .card: 0
                case .message: 1
                case .title: 2
                default: 3
                }
            groups[group].1 += layout.rects(ofToken: i)
        }
        for (colour, rects) in groups where !rects.isEmpty {
            Ink(colour).set(cr)
            for r in rects { cairo_rectangle(cr, r.minX, r.minY - offset, r.width, r.height) }
            cairo_fill(cr)
        }
        cairo_destroy(cr)
        pictures += 1
        return surface
    }

    private func draw(_ cr: OpaquePointer, _ w: Double, _ h: Double) {
        paint(cr, Ink(\.mantle), CGRect(x: 0, y: 0, width: w, height: h))
        guard let layout, let chapter else { return }
        let band = layout.band(ofToken: anchor)
        if !band.isEmpty { paint(cr, Ink(\.overlay, 0.35), band.insetBy(dx: 0, dy: -1).offsetBy(dx: 0, dy: -offset)) }
        if picture == nil { picture = bars(layout, chapter, h) }
        cairo_set_source_surface(cr, picture, 0, 0)
        cairo_paint(cr)
        for r in markRects { paint(cr, Ink(\.red), r) }
    }
}
