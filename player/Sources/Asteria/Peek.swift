import PlayerCore
#if os(macOS)
import SwiftUI
#else
import Foundation
#endif

/// The paragraph around the current word, for the paused view.
enum Peek {
    /// Enough to fill the space without overflowing it.
    static let reach = 55

    /// Fullest first. The paragraph being read is in all of them, so a small
    /// window drops its neighbours and not the text you stopped at.
    static func text(_ reader: Reader) -> [AttributedString] {
        let chapter = reader.chapter
        var at = reader.index
        while at > 0, chapter.tokens[at].tag == .pause { at -= 1 }
        let p = chapter.tokens[at].paragraph
        let here = chapter.range(ofParagraph: p)
        let shown = max(here.lowerBound, at - reach)..<min(here.upperBound, at + reach)
        let current = words(shown, of: here, in: chapter, current: at)
        // A one-line paragraph says little, so show its neighbours too.
        guard here.count < 25 else {
            let near = max(here.lowerBound, at - 12)..<min(here.upperBound, at + 25)
            return [current, words(near, of: here, in: chapter, current: at)]
        }
        let gap = AttributedString("\n\n")
        let before = neighbour(of: p, by: -1, in: chapter).map { words(suffix($0, 30), of: $0, in: chapter, current: nil) + gap }
        let after = neighbour(of: p, by: 1, in: chapter).map { gap + words(prefix($0, 30), of: $0, in: chapter, current: nil) }
        var out = [current]
        if let after { out.insert(current + after, at: 0) }
        if let before { out.insert(before + current, at: 0) }
        if let before, let after { out.insert(before + current + after, at: 0) }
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
        out.foregroundColor = .init(\.faint)
        for i in shown {
            let token = chapter.tokens[i]
            var word = AttributedString(token.text)
            word.foregroundColor = current == nil ? .init(\.faint) : .init(\.subtext)
            if i == current {
                word.foregroundColor = .init(\.text)
                word.backgroundColor = .init(\.red).opacity(0.3)
            }
            out += word
            if !token.glue, i + 1 < shown.upperBound { out += AttributedString(" ") }
        }
        if shown.upperBound < whole.upperBound {
            var more = AttributedString(" …")
            more.foregroundColor = .init(\.faint)
            out += more
        }
        return out
    }
}
