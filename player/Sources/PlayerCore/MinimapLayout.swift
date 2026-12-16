import CoreGraphics

/// Every token of a chapter as a small bar, for the minimap. Pure: no drawing.
public struct MinimapLayout: Sendable {
    /// A 2 pt bar and a 1 pt gap.
    public static let lineHeight: CGFloat = 3
    public static let letterWidth: CGFloat = 1
    public static let inset: CGFloat = 8
    private static let barHeight: CGFloat = 2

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
    private let paragraphStarts: [Int]
    private let bands: [CGRect]

    public init(chapter: Chapter, width: CGFloat) {
        self.width = width
        let left = Self.inset
        let right = max(width - Self.inset, left + 1)
        let tokens = chapter.tokens

        var entries: [Entry] = []
        entries.reserveCapacity(tokens.count)
        var firstOf = [Int](repeating: 0, count: tokens.count)
        var countOf = [Int](repeating: 0, count: tokens.count)
        var lineOf: [Int] = []  // line of each entry
        lineOf.reserveCapacity(tokens.count)
        let starts = Set(chapter.paragraphs.map(\.start))

        var line = 0
        var x = left
        var placed = false  // anything yet
        var fresh = false  // a paragraph has begun and nothing of it is placed
        var extraBlanks = 0

        func add(_ token: Int, _ line: Int, _ x: CGFloat, _ w: CGFloat) {
            let clipped = min(max(w, Self.letterWidth), right - left)
            let rect = CGRect(
                x: x, y: Self.inset + CGFloat(line) * Self.lineHeight, width: clipped, height: Self.barHeight)
            entries.append(Entry(token: token, rect: rect))
            lineOf.append(line)
            countOf[token] += 1
        }

        for (i, token) in tokens.enumerated() {
            if starts.contains(i) { fresh = true }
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
                for (n, text) in token.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    if n > 0 { line += 1 }
                    x = left
                    var lineHasBar = false
                    var start = left
                    for word in text.split(separator: " ") {
                        let w = CGFloat(word.unicodeScalars.count) * Self.letterWidth
                        if x > left, x + w > right {
                            if lineHasBar { add(i, line, start, x - Self.letterWidth - start) }
                            line += 1
                            x = left
                            start = left
                            lineHasBar = false
                        }
                        if !lineHasBar { start = x }
                        lineHasBar = true
                        x += w + Self.letterWidth
                        if w >= right - left { x = right + 1 }  // a huge word fills its line
                    }
                    if lineHasBar { add(i, line, start, min(x - Self.letterWidth, right) - start) }
                }
                x = right + 1  // whatever follows starts on a new line
                continue
            }
            let w = CGFloat(token.text.unicodeScalars.count) * Self.letterWidth
            if x > left, x + w > right {
                line += 1
                x = left
            }
            add(i, line, x, w)
            x += w + (token.glue ? 0 : Self.letterWidth)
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
        height = Self.inset * 2 + CGFloat(lines) * Self.lineHeight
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

    /// The token under a point, or the nearest one. Never a pause.
    public func token(at point: CGPoint) -> Int {
        let lines = lineStart.count - 1
        guard lines > 0 else { return 0 }
        let raw = ((point.y - Self.inset) / Self.lineHeight).rounded(.down)
        var l = Int(min(max(raw, 0), CGFloat(lines - 1)))
        if lineStart[l] == lineStart[l + 1] {
            // A blank line: the nearest line with bars, by distance to its bars.
            func gap(_ n: Int) -> CGFloat {
                let top = Self.inset + CGFloat(n) * Self.lineHeight
                return point.y < top ? top - point.y : max(point.y - (top + Self.barHeight), 0)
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
