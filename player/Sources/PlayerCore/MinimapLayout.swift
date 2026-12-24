#if canImport(CoreGraphics)
import CoreGraphics
#else
import Foundation
#endif

/// Every token of a chapter as a small bar, for the minimap. Pure: no drawing.
public struct MinimapLayout: Sendable {
    /// The sizes the layout works in: the strip's, or a readable view's.
    public struct Metrics: Sendable {
        public var lineHeight, barHeight, space, inset: CGFloat
        /// How wide a word is.
        public var measure: @Sendable (String) -> CGFloat

        public init(
            lineHeight: CGFloat, barHeight: CGFloat, space: CGFloat, inset: CGFloat,
            measure: @escaping @Sendable (String) -> CGFloat
        ) {
            self.lineHeight = lineHeight
            self.barHeight = barHeight
            self.space = space
            self.inset = inset
            self.measure = measure
        }

        /// A 2 pt bar and a 1 pt gap, one point per Unicode scalar.
        public static let strip = Metrics(
            lineHeight: 3, barHeight: 2, space: 1, inset: 8, measure: { CGFloat($0.unicodeScalars.count) })
    }

    /// The strip's values, for the views and tests that draw it.
    public static let lineHeight = Metrics.strip.lineHeight
    public static let inset = Metrics.strip.inset
    /// No bar is thinner than this.
    private static let minWidth: CGFloat = 1

    public let metrics: Metrics
    private let chapter: Chapter

    public let width: CGFloat
    public let height: CGFloat

    private struct Entry: Sendable {
        let token: Int
        let rect: CGRect
    }

    /// Bars in reading order, so also grouped by line and sorted by x within one.
    private let entries: [Entry]
    /// `lineStart[l]..<lineStart[l + 1]` are the entries on line `l`; blank lines are empty.
    private let lineStart: [Int]
    /// Per token: where its entries begin and how many.
    private let first: [Int]
    private let count: [Int]
    /// For a card, the text each of its entries holds.
    private let cardText: [Int: [Range<String.Index>]]
    private let paragraphStarts: [Int]
    private let bands: [CGRect]

    public init(chapter: Chapter, width: CGFloat, metrics: Metrics = .strip) {
        self.width = width
        self.metrics = metrics
        self.chapter = chapter
        let (lineHeight, barHeight, space, inset) = (metrics.lineHeight, metrics.barHeight, metrics.space, metrics.inset)
        let left = inset
        let right = max(width - inset, left + 1)
        let tokens = chapter.tokens

        var entries: [Entry] = []
        entries.reserveCapacity(tokens.count)
        var firstOf = [Int](repeating: 0, count: tokens.count)
        var countOf = [Int](repeating: 0, count: tokens.count)
        var lineOf: [Int] = []  // line of each entry
        lineOf.reserveCapacity(tokens.count)
        var nextParagraph = 0
        var cardText: [Int: [Range<String.Index>]] = [:]

        var line = 0
        var x = left
        var placed = false  // anything yet
        var fresh = false  // a paragraph has begun and nothing of it is placed
        var extraBlanks = 0

        func add(_ token: Int, _ line: Int, _ x: CGFloat, _ w: CGFloat) {
            let clipped = min(max(w, Self.minWidth), right - left)
            let rect = CGRect(x: x, y: inset + CGFloat(line) * lineHeight, width: clipped, height: barHeight)
            entries.append(Entry(token: token, rect: rect))
            lineOf.append(line)
            countOf[token] += 1
        }

        for (i, token) in tokens.enumerated() {
            while nextParagraph < chapter.paragraphs.count, chapter.paragraphs[nextParagraph].start <= i {
                fresh = true
                nextParagraph += 1
            }
            firstOf[i] = entries.count
            if token.tag == .pause {
                // The chapter-end pause is just the end; any other is a scene break.
                if i != tokens.count - 1 { extraBlanks += 1 }
                continue
            }
            if fresh {
                if placed { line += 2 + extraBlanks }  // end the line, one blank, scene breaks
                x = left
                fresh = false
                extraBlanks = 0
            }
            placed = true
            if token.tag == .card {
                // A block: each "\n" line starts a new line, and long ones wrap.
                let whole = token.text
                var spans: [Range<String.Index>] = []
                for (n, text) in whole.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    if n > 0 { line += 1 }
                    x = left
                    var lineHasBar = false
                    var start = left
                    var from = text.startIndex  // the first word of this line's bar
                    var to = text.startIndex
                    for word in text.split(separator: " ") {
                        let w = metrics.measure(String(word))
                        if x > left, x + w > right {
                            if lineHasBar {
                                add(i, line, start, x - space - start)
                                spans.append(from..<to)
                            }
                            line += 1
                            x = left
                            start = left
                            lineHasBar = false
                        }
                        if !lineHasBar {
                            start = x
                            from = word.startIndex
                        }
                        lineHasBar = true
                        to = word.endIndex
                        x += w + space
                        if w >= right - left { x = right + 1 }  // a huge word fills its line
                    }
                    if lineHasBar {
                        add(i, line, start, min(x - space, right) - start)
                        spans.append(from..<to)
                    }
                }
                cardText[i] = spans
                x = right + 1  // whatever follows starts on a new line
                continue
            }
            let w = metrics.measure(token.text)
            if x > left, x + w > right {
                line += 1
                x = left
            }
            add(i, line, x, w)
            x += w + (token.glue ? 0 : space)
            if w >= right - left { x = right + 1 }
        }

        let lines = placed ? line + 1 : 0
        var lineStart = [Int](repeating: entries.count, count: lines + 1)
        for e in stride(from: lineOf.count - 1, through: 0, by: -1) { lineStart[lineOf[e]] = e }
        for l in stride(from: lines - 1, through: 0, by: -1) where lineStart[l] > lineStart[l + 1] {
            lineStart[l] = lineStart[l + 1]
        }
        self.entries = entries
        self.lineStart = lineStart
        first = firstOf
        count = countOf
        height = inset * 2 + CGFloat(lines) * lineHeight
        self.cardText = cardText
        paragraphStarts = chapter.paragraphs.map(\.start)

        var bands: [CGRect] = []
        for (p, para) in chapter.paragraphs.enumerated() {
            let end = p + 1 < chapter.paragraphs.count ? chapter.paragraphs[p + 1].start : tokens.count
            var top = CGFloat.greatestFiniteMagnitude
            var bottom = -CGFloat.greatestFiniteMagnitude
            for t in para.start..<max(end, para.start) where countOf[t] > 0 {
                for e in firstOf[t]..<firstOf[t] + countOf[t] {
                    top = min(top, entries[e].rect.minY)
                    bottom = max(bottom, entries[e].rect.maxY)
                }
            }
            bands.append(top <= bottom ? CGRect(x: 0, y: top, width: width, height: bottom - top) : .zero)
        }
        self.bands = bands
    }

    /// One per line the token covers; empty for pauses.
    public func rects(ofToken i: Int) -> [CGRect] {
        guard first.indices.contains(i) else { return [] }
        return entries[first[i]..<first[i] + count[i]].map(\.rect)
    }

    /// The token's whole paragraph at full strip width; empty for a pause on its own.
    public func band(ofToken i: Int) -> CGRect {
        var lo = 0
        var hi = paragraphStarts.count
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if paragraphStarts[mid] <= i { lo = mid } else { hi = mid }
        }
        return bands.indices.contains(lo) ? bands[lo] : .zero
    }

    /// What the token's nth rect holds: a card's words on that line, else the whole text.
    public func text(ofToken i: Int, rect n: Int) -> Substring {
        guard chapter.tokens.indices.contains(i) else { return "" }
        let text = chapter.tokens[i].text
        guard let spans = cardText[i], spans.indices.contains(n) else { return Substring(text) }
        return text[spans[n]]
    }

    /// The tokens from the first to the last with a rect in the lines from `from` to `to` (in y).
    /// Pauses in between are included; empty when no word is there.
    public func tokens(inLinesFrom from: CGFloat, to: CGFloat) -> Range<Int> {
        let lines = lineStart.count - 1
        let (h, bar, top) = (metrics.lineHeight, metrics.barHeight, metrics.inset)
        // A line is in the band when its bar overlaps it.
        let lo = max(Int(((from - top - bar) / h).rounded(.down)) + 1, 0)
        let hi = min(Int(((to - top) / h).rounded(.up)), lines)
        guard lo < hi, lineStart[lo] < lineStart[hi] else { return 0..<0 }
        return entries[lineStart[lo]].token..<entries[lineStart[hi] - 1].token + 1
    }

    /// The token under a point, or the nearest one. Never a pause.
    public func token(at point: CGPoint) -> Int {
        let lines = lineStart.count - 1
        guard lines > 0 else { return 0 }
        let raw = ((point.y - metrics.inset) / metrics.lineHeight).rounded(.down)
        var l = Int(min(max(raw, 0), CGFloat(lines - 1)))
        if lineStart[l] == lineStart[l + 1] {
            // A blank line: the nearest line with bars, by distance to its bars.
            func gap(_ n: Int) -> CGFloat {
                let top = metrics.inset + CGFloat(n) * metrics.lineHeight
                return point.y < top ? top - point.y : max(point.y - (top + metrics.barHeight), 0)
            }
            var up = l - 1
            var down = l + 1
            while up >= 0, lineStart[up] == lineStart[up + 1] { up -= 1 }
            while down < lines, lineStart[down] == lineStart[down + 1] { down += 1 }
            if up < 0 {
                l = down
            } else if down >= lines {
                l = up
            } else {
                l = gap(up) <= gap(down) ? up : down
            }
        }
        var best = lineStart[l]
        var bestGap = CGFloat.greatestFiniteMagnitude
        for e in lineStart[l]..<lineStart[l + 1] {
            let r = entries[e].rect
            let gap = point.x < r.minX ? r.minX - point.x : max(point.x - r.maxX, 0)
            if gap < bestGap {
                best = e
                bestGap = gap
            }
            if gap == 0 { break }
        }
        return entries[best].token
    }

    /// The least scrolling from `offset` that shows `y` with a margin of min(60, viewHeight / 4).
    public static func scroll(from offset: CGFloat, toShow y: CGFloat, viewHeight: CGFloat, contentHeight: CGFloat)
        -> CGFloat
    {
        let most = contentHeight - viewHeight
        guard most > 0 else { return 0 }
        let margin = min(60, viewHeight / 4)
        var result = offset
        if y - margin < result {
            result = y - margin
        } else if y + margin > result + viewHeight {
            result = y + margin - viewHeight
        }
        return min(max(result, 0), most)
    }
}
