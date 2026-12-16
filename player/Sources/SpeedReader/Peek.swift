import PlayerCore
import SwiftUI

/// The paragraph around the current word, for the paused view.
enum Peek {
    /// Enough to fill the space without overflowing it.
    static let reach = 55

    static func text(_ reader: Reader) -> AttributedString {
        let chapter = reader.chapter
        var at = reader.index
        while at > 0, chapter.tokens[at].tag == .pause { at -= 1 }
        let here = chapter.range(ofParagraph: chapter.tokens[at].paragraph)
        var out = AttributedString()
        // A one-line paragraph says little, so show its neighbours too.
        if here.count < 25, let before = neighbour(of: chapter.tokens[at].paragraph, by: -1, in: chapter) {
            out += words(suffix(before, 30), of: before, in: chapter, current: nil) + AttributedString("\n\n")
        }
        let shown = max(here.lowerBound, at - reach)..<min(here.upperBound, at + reach)
        out += words(shown, of: here, in: chapter, current: at)
        if here.count < 25, let after = neighbour(of: chapter.tokens[at].paragraph, by: 1, in: chapter) {
            out += AttributedString("\n\n") + words(prefix(after, 30), of: after, in: chapter, current: nil)
        }
        return out
    }

    private static func suffix(_ r: Range<Int>, _ n: Int) -> Range<Int> { max(r.lowerBound, r.upperBound - n)..<r.upperBound }
    private static func prefix(_ r: Range<Int>, _ n: Int) -> Range<Int> { r.lowerBound..<min(r.upperBound, r.lowerBound + n) }

    private static func neighbour(of p: Int, by step: Int, in chapter: Chapter) -> Range<Int>? {
        var q = p + step
        while chapter.paragraphs.indices.contains(q) {
            let range = chapter.range(ofParagraph: q)
            let tag = chapter.tokens[range.lowerBound].tag
            if tag == .card || tag == .title { return nil }
            if tag != .pause { return range }
            q += step
        }
        return nil
    }

    private static func words(_ shown: Range<Int>, of whole: Range<Int>, in chapter: Chapter, current: Int?) -> AttributedString {
        var out = AttributedString(shown.lowerBound > whole.lowerBound ? "… " : "")
        out.foregroundColor = .init(\.overlay)
        for i in shown {
            let token = chapter.tokens[i]
            var word = AttributedString(token.text)
            word.foregroundColor = current == nil ? .init(\.overlay) : .init(\.subtext)
            if i == current {
                word.foregroundColor = .init(\.text)
                word.backgroundColor = .init(\.red).opacity(0.3)
            }
            out += word
            if !token.glue, i + 1 < shown.upperBound { out += AttributedString(" ") }
        }
        if shown.upperBound < whole.upperBound {
            var more = AttributedString(" …")
            more.foregroundColor = .init(\.overlay)
            out += more
        }
        return out
    }
}
