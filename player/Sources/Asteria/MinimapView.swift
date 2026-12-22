import AppKit
import PlayerCore
import SwiftUI

/// The whole chapter shrunk to bars, with the current paragraph and word marked.
final class MinimapView: NSView {
    /// A click or drag on the strip names a token.
    var onPick: ((Int) -> Void)?
    /// The button came up, so the place can be saved.
    var onRelease: (() -> Void)?
    private(set) var layout: MinimapLayout?
    private(set) var offset: CGFloat = 0
    /// Times the chapter image was rendered; the tests read it to prove `current` is cheap.
    private(set) var chapterDraws = 0

    private var chapter: Chapter?
    private var image: CGImage?
    private var imageScale: CGFloat = 0
    private var shown = 0
    /// What the band and mark follow: `shown`, or the word before it while resting on a pause.
    private var anchor = 0
    /// The button is down: the strip stays put so the word under the pointer is the one picked.
    private var dragging = false
    /// The word the last click or drag named.
    private var picked: Int?

    var current: Int {
        get { shown }
        set { move(to: newValue) }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = true  // off by default; a scrolled chapter would draw above the strip
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    /// The mark as drawn, in view coordinates.
    var markRects: [CGRect] { marks(of: anchor).map { $0.offsetBy(dx: 0, dy: -offset) } }

    func show(_ chapter: Chapter?, current: Int) {
        self.chapter = chapter
        shown = current
        anchor = resolve(current)
        offset = 0
        rebuild()
        scrollToCurrent()
        needsDisplay = true
    }

    /// Pauses have no bars, so they borrow the nearest earlier word (or the first one).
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
        let old = dirtyRect(for: anchor)
        anchor = next
        let before = offset
        if !dragging { scrollToCurrent() }
        if offset != before {
            needsDisplay = true
        } else {
            setNeedsDisplay(old)
            setNeedsDisplay(dirtyRect(for: anchor))
        }
    }

    /// The band as drawn: 1 pt taller than the paragraph's bars, in view coordinates.
    private func bandRect(of token: Int) -> CGRect {
        let b = layout?.band(ofToken: token) ?? .zero
        return b.isEmpty ? .zero : b.insetBy(dx: 0, dy: -1).offsetBy(dx: 0, dy: -offset)
    }

    /// Everything drawn for a token, in view coordinates: its band and its mark.
    func dirtyRect(for token: Int) -> CGRect {
        let t = resolve(token)
        return marks(of: t).reduce(bandRect(of: t)) { $0.union($1.offsetBy(dx: 0, dy: -offset)) }
    }

    /// The mark: the token's bar grown by 1 pt, and at least 4 pt wide. A status
    /// window is marked on its first line only, or it would be one red block.
    private func marks(of token: Int) -> [CGRect] {
        (layout?.rects(ofToken: token) ?? []).prefix(1).map {
            var r = $0.insetBy(dx: -1, dy: -1)
            if r.width < 4 { r = r.insetBy(dx: (r.width - 4) / 2, dy: 0) }
            return r
        }
    }

    private func scrollToCurrent() {
        guard let layout else { offset = 0; return }
        guard let y = layout.rects(ofToken: anchor).first?.midY else { return }
        offset = MinimapLayout.scroll(
            from: offset, toShow: y, viewHeight: bounds.height, contentHeight: layout.height)
    }

    /// The colours changed, and they're baked into the image.
    func restyle() {
        render()
        needsDisplay = true
    }

    private var scale: CGFloat { window?.backingScaleFactor ?? 2 }

    private func rebuild() {
        guard let chapter, bounds.width > 0 else {
            layout = nil
            image = nil
            return
        }
        layout = MinimapLayout(chapter: chapter, width: bounds.width)
        render()
    }

    /// One image of every bar. `current` and scrolling only ever blit it.
    private func render() {
        guard let chapter, let layout else { return }
        let s = scale
        imageScale = s
        chapterDraws += 1
        let (w, h) = (Int((layout.width * s).rounded(.up)), Int((layout.height * s).rounded(.up)))
        guard w > 0, h > 0,
            let context = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            image = nil
            return
        }
        // Draw top-down, like the view.
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: s, y: -s)
        var groups: [(NSColor, [CGRect])] = [
            (Theme.teal, []), (Theme.lavender, []), (Theme.title, []), (Theme.subtext, []),
        ]
        for (i, token) in chapter.tokens.enumerated() {
            let group =
                switch token.tag {
                case .system, .card: 0
                case .message: 1
                case .title: 2
                default: 3
                }
            groups[group].1.append(contentsOf: layout.rects(ofToken: i))
        }
        for (color, rects) in groups where !rects.isEmpty {
            context.setFillColor(color.cgColor)
            context.fill(rects)
        }
        image = context.makeImage()
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        dragging = true
        pick(event)
    }

    override func mouseDragged(with event: NSEvent) { pick(event) }

    override func mouseUp(with event: NSEvent) {
        dragging = false
        let before = offset
        scrollToCurrent()
        if offset != before { needsDisplay = true }
        onRelease?()
    }

    /// Hiding the strip mid-drag loses the mouse-up, which would leave it unable to scroll.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { dragging = false }
    }

    private func pick(_ event: NSEvent) {
        guard let layout else { return }
        let point = convert(event.locationInWindow, from: nil)
        let token = layout.token(at: CGPoint(x: point.x, y: point.y + offset))
        // A drag that reaches the chapter's first or last word taps the finger once.
        let edge = token == 0 || token >= (chapter?.tokens.count ?? 0) - 2
        if event.type == .leftMouseDragged, edge, token != picked {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        picked = token
        onPick?(token)
    }

    override func setFrameSize(_ size: NSSize) {
        let (oldWidth, oldHeight) = (frame.width, frame.height)
        super.setFrameSize(size)
        if size.width != oldWidth {
            rebuild()
            scrollToCurrent()
        } else if size.height != oldHeight {
            scrollToCurrent()
        }
        needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if layout != nil, scale != imageScale {
            render()
            needsDisplay = true
        }
    }

    override func draw(_ dirty: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setFillColor(Theme.mantle.cgColor)
        context.fill(bounds)
        guard let layout else { return }
        let band = bandRect(of: anchor)
        if !band.isEmpty {
            context.setFillColor(Theme.overlay.withAlphaComponent(0.35).cgColor)
            context.fill(band)
        }
        if let image {
            // The view is flipped, so a CGImage would come out upside down.
            context.saveGState()
            context.translateBy(x: 0, y: layout.height - offset)
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(x: 0, y: 0, width: layout.width, height: layout.height))
            context.restoreGState()
        }
        context.setFillColor(Theme.red.cgColor)
        context.fill(markRects)
    }
}

struct MinimapHost: NSViewRepresentable {
    let view: MinimapView
    func makeNSView(context: Context) -> MinimapView { view }
    func updateNSView(_ view: MinimapView, context: Context) {}
}
