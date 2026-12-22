import AppKit
import PlayerCore
import SwiftUI

/// Word widths from Core Text, one scalar at a time and remembered. With kerning
/// and ligatures off a word is the sum of its letters, so the layout's rects and
/// the drawn text agree.
final class GlyphWidths: @unchecked Sendable {
    let font: NSFont
    private var table = [CGFloat](repeating: -1, count: 0x10000)  // the BMP
    private var rest: [UInt32: CGFloat] = [:]

    init(font: NSFont) {
        self.font = font
        // Latin text then costs a lookup in `show`, not a Core Text call.
        for v in 0x20..<0x250 { _ = width(of: Unicode.Scalar(v)!) }
    }

    var attributes: [NSAttributedString.Key: Any] { [.font: font, .kern: 0, .ligature: 0] }

    private func width(of scalar: Unicode.Scalar) -> CGFloat {
        let v = scalar.value
        if v < 0x10000, table[Int(v)] >= 0 { return table[Int(v)] }
        if let w = rest[v] { return w }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(scalar), attributes: attributes))
        let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        if v < 0x10000 { table[Int(v)] = w } else { rest[v] = w }
        return w
    }

    func measure(_ text: String) -> CGFloat { text.unicodeScalars.reduce(0) { $0 + width(of: $1) } }
}

/// The chapter as readable text, scrolled, with the current paragraph and word marked.
final class ZoomView: NSView {
    /// A click on (or nearest to) a word names a token.
    var onPick: ((Int) -> Void)?
    private(set) var layout: MinimapLayout?
    private(set) var offset: CGFloat = 0

    private var widths = GlyphWidths(font: Theme.reading(17))
    private var face = Theme.face
    private var chapter: Chapter?
    private var shown = 0
    /// What the band and mark follow: `shown`, or the word before it while resting on a pause.
    private var anchor = 0

    private static let corner: CGFloat = 14

    var current: Int {
        get { shown }
        set { move(to: newValue) }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = true  // off by default; a scrolled chapter would draw outside the card
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    // The corners show what is behind.
    override var isOpaque: Bool { false }

    private var metrics: MinimapLayout.Metrics {
        let widths = widths
        return .init(lineHeight: 26, barHeight: 22, space: 5, inset: 28, measure: { widths.measure($0) })
    }

    /// The current word's rects as drawn, in view coordinates.
    var markRects: [CGRect] { (layout?.rects(ofToken: anchor) ?? []).map { $0.offsetBy(dx: 0, dy: -offset) } }

    func show(_ chapter: Chapter?, current: Int) {
        if face != Theme.face {
            face = Theme.face
            widths = GlyphWidths(font: Theme.reading(17))
        }
        self.chapter = chapter
        shown = current
        anchor = resolve(current)
        rebuild()
        centre()
        needsDisplay = true
    }

    /// Pauses have no text, so they borrow the nearest earlier word (or the first one).
    private func resolve(_ token: Int) -> Int {
        guard let tokens = chapter?.tokens, tokens.indices.contains(token), tokens[token].tag == .pause else {
            return token
        }
        return tokens[...token].lastIndex { $0.tag != .pause } ?? tokens.firstIndex { $0.tag != .pause } ?? token
    }

    private func move(to token: Int) {
        guard token != shown else { return }
        shown = token
        let next = resolve(token)
        guard next != anchor else { return }
        setNeedsDisplay(dirtyRect(for: anchor))
        anchor = next
        setNeedsDisplay(dirtyRect(for: anchor))
    }

    private func clamp(_ y: CGFloat) -> CGFloat {
        min(max(y, 0), max((layout?.height ?? 0) - bounds.height, 0))
    }

    /// The current word in the middle of the view, as far as the chapter's ends allow.
    private func centre() {
        guard let y = layout?.rects(ofToken: anchor).first?.midY else { offset = 0; return }
        offset = clamp(y - bounds.height / 2)
    }

    private func bandRect(of token: Int) -> CGRect {
        let b = layout?.band(ofToken: token) ?? .zero
        return b.isEmpty ? .zero : b.insetBy(dx: 0, dy: -2).offsetBy(dx: 0, dy: -offset)
    }

    /// Everything drawn for a token, in view coordinates: its band and its words, 2 pt wider for overhang.
    func dirtyRect(for token: Int) -> CGRect {
        let t = resolve(token)
        let rects = (layout?.rects(ofToken: t) ?? []).map { $0.offsetBy(dx: 0, dy: -offset) }
        return rects.reduce(bandRect(of: t)) { $0.union($1) }.insetBy(dx: -2, dy: -2)
    }

    private func rebuild() {
        guard let chapter, bounds.width > 0 else {
            layout = nil
            return
        }
        layout = MinimapLayout(chapter: chapter, width: bounds.width, metrics: metrics)
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let layout else { return }
        let point = convert(event.locationInWindow, from: nil)
        onPick?(layout.token(at: CGPoint(x: point.x, y: point.y + offset)))
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10
        let next = clamp(offset - delta)
        guard next != offset else { return }
        offset = next
        needsDisplay = true
    }

    override func setFrameSize(_ size: NSSize) {
        let oldWidth = frame.width
        super.setFrameSize(size)
        if size.width != oldWidth { rebuild() }
        offset = clamp(offset)
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let card = NSBezierPath(roundedRect: bounds, xRadius: Self.corner, yRadius: Self.corner)
        context.saveGState()
        card.addClip()
        context.setFillColor(Theme.mantle.cgColor)
        context.fill(dirty)
        if let layout {
            let band = bandRect(of: anchor)
            if !band.isEmpty {
                context.setFillColor(Theme.surface.cgColor)
                context.fill(band)
            }
            drawWords(context, layout, dirty.insetBy(dx: -2, dy: -2))
            fadeEdges(context, layout)
        }
        context.restoreGState()
        // On top, so a band reaching the edge doesn't cover it.
        let edge = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Self.corner - 0.5, yRadius: Self.corner - 0.5)
        edge.lineWidth = 1
        Theme.surface.setStroke()
        edge.stroke()
    }

    /// The text runs out softly where there's more of it, instead of through the middle of a line.
    private func fadeEdges(_ context: CGContext, _ layout: MinimapLayout) {
        let depth: CGFloat = 28
        let ink = Theme.mantle
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [ink.cgColor, ink.withAlphaComponent(0).cgColor] as CFArray, locations: nil)
        else { return }
        let (top, bottom) = (bounds.minY, bounds.maxY)
        if offset > 0.5 {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: top + depth), options: [])
        }
        if offset < layout.height - bounds.height - 0.5 {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: bottom), end: CGPoint(x: 0, y: bottom - depth), options: [])
        }
    }

    /// Only the lines in `area`, which is in view coordinates.
    private func drawWords(_ context: CGContext, _ layout: MinimapLayout, _ area: CGRect) {
        guard let chapter else { return }
        let font = widths.font
        // Centre the glyphs' height in the line.
        let baseline = (layout.metrics.barHeight - (font.ascender - font.descender)) / 2 + font.ascender
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)  // the view is flipped
        for i in layout.tokens(inLinesFrom: area.minY + offset, to: area.maxY + offset) {
            let token = chapter.tokens[i]
            guard token.tag != .pause else { continue }
            let color = i == anchor ? Theme.red : token.tag == .card ? Theme.teal : Theme.color(for: token.tag)
            for (n, rect) in layout.rects(ofToken: i).enumerated() {
                let r = rect.offsetBy(dx: 0, dy: -offset)
                guard r.intersects(area) else { continue }
                let text = layout.text(ofToken: i, rect: n)
                // A word wider than its line is squeezed to fit rather than cut.
                let full = token.tag == .card ? text.split(separator: " ").reduce(0) { $0 + widths.measure(String($1)) }
                    + CGFloat(max(text.split(separator: " ").count - 1, 0)) * layout.metrics.space : widths.measure(String(text))
                let squeeze = min(r.width / max(full, 1), 1)
                context.saveGState()
                context.translateBy(x: r.minX, y: 0)
                context.scaleBy(x: squeeze, y: 1)
                var x: CGFloat = 0
                for word in text.split(separator: " ") {
                    var attributes = widths.attributes
                    attributes[.foregroundColor] = color
                    let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(word), attributes: attributes))
                    context.textPosition = CGPoint(x: x, y: r.minY + baseline)
                    CTLineDraw(line, context)
                    x += widths.measure(String(word)) + layout.metrics.space
                }
                context.restoreGState()
            }
        }
    }
}

struct ZoomHost: NSViewRepresentable {
    let view: ZoomView
    func makeNSView(context: Context) -> ZoomView { view }
    func updateNSView(_ view: ZoomView, context: Context) {}
}
