import AppKit
import PlayerCore
import SwiftUI

/// Where a word goes so that its anchor letter's centre lands on a fixed x.
struct WordLayout {
    /// Drawn in order, the anchor last so a close neighbour can't cover its edge.
    let runs: [CTRun]
    /// Left end of the baseline, before scaling around the anchor.
    let originX: CGFloat
    let scale: CGFloat

    init?(_ token: Token, font: NSFont, anchorX: CGFloat, width: CGFloat) {
        guard !token.text.isEmpty else { return nil }
        let text = NSMutableAttributedString(
            string: token.text,
            // Ligatures would fuse the anchor letter with its neighbour.
            attributes: [.font: font, .ligature: 0, .foregroundColor: Theme.color(for: token.tag)])
        let range = token.anchorRange
        text.addAttribute(.foregroundColor, value: Theme.red, range: range)
        let line = CTLineCreateWithAttributedString(text)

        // The anchor has its own colour, so it is its own run. Centre on the
        // ink of the letter, not its advance: "i" and "W" then line up alike.
        var ink = CGRect.null
        var plain: [CTRun] = []
        var red: [CTRun] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let r = CTRunGetStringRange(run)
            if r.location < range.upperBound, r.location + r.length > range.location {
                ink = ink.union(CTRunGetImageBounds(run, nil, CFRange()))
                red.append(run)
            } else {
                plain.append(run)
            }
        }
        runs = plain + red
        let start = CTLineGetOffsetForStringIndex(line, range.location, nil)
        let anchor = ink.isNull || ink.isEmpty ? start : ink.midX
        originX = anchorX - anchor

        // Very long words shrink around the anchor, which stays where it is.
        let margin: CGFloat = 24
        let left = anchor
        let right = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) - anchor
        let fit = min((anchorX - margin) / max(left, 1), (width - anchorX - margin) / max(right, 1), 1)
        scale = max(fit, 0.3)
    }
}

/// Draws one word, and runs the clock while reading.
final class WordView: NSView {
    var token: Token? {
        didSet { if token != oldValue { needsDisplay = true } }
    }
    /// Leaves the word out for a moment, between two that look the same.
    var blank = false {
        didSet { if blank != oldValue { needsDisplay = true } }
    }
    /// The lines and ticks that show where to look.
    var guides = true {
        didSet { if guides != oldValue { needsDisplay = true } }
    }
    /// A set size, for the sample in Settings. Otherwise the window decides.
    var fixedSize: CGFloat? {
        didSet { if fixedSize != oldValue { needsDisplay = true } }
    }
    /// Called each frame with the time it will be on screen and its length.
    var onFrame: ((_ shownAt: Double, _ frame: Double) -> Void)?
    var running = false {
        didSet {
            if link == nil, running {
                link = displayLink(target: self, selector: #selector(step))
                link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                link?.add(to: .main, forMode: .common)
            }
            link?.isPaused = !running
        }
    }
    private var link: CADisplayLink?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsDisplay = true
    }

    @objc private func step(_ link: CADisplayLink) {
        onFrame?(link.targetTimestamp, link.targetTimestamp - link.timestamp)
    }

    /// Put a change on screen now instead of at the end of the run loop.
    func flush() {
        displayIfNeeded()
    }

    /// Where the guide lines start and how far they go, as shares of the width. The paused text starts there too.
    static let column = (start: 0.12, width: 0.76)
    var anchorX: CGFloat { (bounds.width * 0.42).rounded() }
    var centreY: CGFloat { (bounds.height * (fixedSize == nil ? 0.58 : 0.5)).rounded() }
    /// The reader's chosen text size, on top of what suits the window.
    var textScale: CGFloat = 1 {
        didSet { if textScale != oldValue { needsDisplay = true } }
    }
    var fontSize: CGFloat { fixedSize.map { ($0 * textScale).rounded() } ?? Self.fontSize(in: bounds.size, scale: textScale) }
    static func fontSize(in size: CGSize, scale: CGFloat) -> CGFloat {
        (min(max(min(size.width / 13, size.height / 6.5), 32), 110) * scale).rounded()
    }

    override func draw(_ dirty: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setFillColor(Theme.base.cgColor)
        context.fill(bounds)
        guard token?.tag != .card else { return }

        let font = Theme.reading(fontSize)
        let (x, y) = (anchorX, centreY)
        if guides {
            context.setFillColor(Theme.surface.cgColor)
            let reach = fontSize * 1.05
            for edge in [y + reach, y - reach] {
                context.fill(CGRect(x: bounds.width * Self.column.start, y: edge, width: bounds.width * Self.column.width, height: 1))
            }
            context.fill(CGRect(x: x - 1, y: y + reach - 12, width: 2, height: 12))
            context.fill(CGRect(x: x - 1, y: y - reach, width: 2, height: 12))
        }

        guard !blank, let token, let word = WordLayout(token, font: font, anchorX: x, width: bounds.width) else { return }
        // By default glyphs snap to whole pixels, which moves the anchor by up
        // to a pixel from word to word.
        context.setAllowsFontSubpixelPositioning(true)
        context.setShouldSubpixelPositionFonts(true)
        context.setAllowsFontSubpixelQuantization(false)
        context.setShouldSubpixelQuantizeFonts(false)
        context.translateBy(x: x, y: y - font.xHeight / 2 * word.scale)
        context.scaleBy(x: word.scale, y: word.scale)
        context.textMatrix = .identity
        context.translateBy(x: word.originX - x, y: 0)
        context.textPosition = .zero
        for run in word.runs { CTRunDraw(run, context, CFRange()) }
    }
}

struct WordViewHost: NSViewRepresentable {
    let view: WordView
    func makeNSView(context: Context) -> WordView { view }
    func updateNSView(_ view: WordView, context: Context) {}
}
