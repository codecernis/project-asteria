#if canImport(CoreGraphics)
import CoreGraphics
#else
import Foundation
#endif
import Testing

@testable import PlayerCore

private let width: CGFloat = 110
private let inset = MinimapLayout.inset

private func words(_ c: Chapter) -> [Int] { c.tokens.indices.filter { c.tokens[$0].tag != .pause } }

@Test func everyWordHasAPlaceInsideTheStrip() {
    let layout = MinimapLayout(chapter: long, width: width)
    for i in long.tokens.indices {
        let rects = layout.rects(ofToken: i)
        if long.tokens[i].tag == .pause {
            #expect(rects.isEmpty)
            continue
        }
        #expect(!rects.isEmpty)
        for r in rects {
            #expect(r.minX >= inset && r.maxX <= width - inset)
            #expect(r.minY >= 0 && r.maxY <= layout.height)
        }
    }
}

@Test func wordsReadInOrder() {
    let c = chapter("C", ["one two three four five six seven eight nine ten eleven twelve", "a card here"], cards: [1])
    for chapter in [long, c] {
        let layout = MinimapLayout(chapter: chapter, width: width)
        let all = chapter.tokens.indices.flatMap { layout.rects(ofToken: $0) }
        for (a, b) in zip(all, all.dropFirst()) {
            #expect(b.minY > a.minY || (b.minY == a.minY && b.minX > a.minX))
        }
        for (n, a) in all.enumerated() { for b in all[(n + 1)...] where a.intersects(b) { Issue.record("overlap") } }
    }
}

@Test func aHugeWordIsClipped() {
    let c = chapter("C", ["small \(String(repeating: "x", count: 300)) after"])
    let layout = MinimapLayout(chapter: c, width: width)
    let rects = layout.rects(ofToken: 1)
    #expect(rects.count == 1)
    #expect(rects[0].width <= width - 2 * inset)
    // It gets a line to itself.
    #expect(layout.rects(ofToken: 0)[0].minY < rects[0].minY)
    #expect(layout.rects(ofToken: 2)[0].minY > rects[0].minY)
}

@Test func cardsCoverSeveralLines() {
    let c = chapter("C", ["before", "Name: Kim\nAge: 28", "after"], cards: [1])
    let rects = MinimapLayout(chapter: c, width: width).rects(ofToken: 1)
    #expect(rects.count == 2)
    #expect(rects[0].minY != rects[1].minY)
}

@Test func theBandCoversTheWholeParagraph() {
    let layout = MinimapLayout(chapter: long, width: width)
    let p = 37
    let mine = long.range(ofParagraph: p)
    let band = layout.band(ofToken: mine.lowerBound + 2)
    #expect(band.minX == 0 && band.width == width)
    for i in long.tokens.indices {
        for r in layout.rects(ofToken: i) {
            if mine.contains(i) { #expect(band.contains(r)) } else { #expect(!band.intersects(r)) }
        }
    }
    #expect(layout.band(ofToken: mine.lowerBound) == band)
}

@Test func pickingAWordsRectFindsThatWord() {
    let c = chapter("C", ["a b c d e f g h i j k l m n o p q r s t u v w x y z", "Name: Kim\nAge: 28", "end"], cards: [1])
    for chapter in [long, c] {
        let layout = MinimapLayout(chapter: chapter, width: width)
        for i in chapter.tokens.indices {
            for r in layout.rects(ofToken: i) {
                #expect(layout.token(at: CGPoint(x: r.midX, y: r.midY)) == i)
            }
        }
    }
}

@Test func pickingEmptySpaceFindsTheNearestWord() {
    let layout = MinimapLayout(chapter: long, width: width)
    let w = words(long)
    #expect(layout.token(at: CGPoint(x: -50, y: -50)) == w.first)
    #expect(layout.token(at: CGPoint(x: 500, y: layout.height + 500)) == w.last)
    // The blank line above paragraph 5 belongs to a neighbour, never a pause.
    let first = long.paragraphs[5].start
    let r = layout.rects(ofToken: first)[0]
    let hit = layout.token(at: CGPoint(x: r.midX, y: r.minY - MinimapLayout.lineHeight))
    #expect(long.tokens[hit].tag != .pause)
    #expect(abs(layout.rects(ofToken: hit)[0].minY - r.minY) <= MinimapLayout.lineHeight * 2)
}

@Test func aSceneBreakAddsOneBlankLine() {
    var c = chapter("C", ["one", "two"])
    let plain = MinimapLayout(chapter: c, width: width)
    var tokens = c.tokens
    tokens.insert(Token(text: "", tag: .pause, weight: 2, paragraph: 1), at: 1)
    c = Chapter(
        title: "C", paragraphs: [Paragraph(start: 0, hash: "a"), Paragraph(start: 1, hash: "b"), Paragraph(start: 2, hash: "c")],
        tokens: tokens)
    let broken = MinimapLayout(chapter: c, width: width)
    #expect(broken.rects(ofToken: 2)[0].minY - plain.rects(ofToken: 1)[0].minY == MinimapLayout.lineHeight)
    // The chapter-end pause adds nothing.
    #expect(broken.height - plain.height == MinimapLayout.lineHeight)
}

@Test func scrollMovesOnlyWhenNeeded() {
    func s(_ offset: CGFloat, _ y: CGFloat, _ view: CGFloat = 600, _ content: CGFloat = 2000) -> CGFloat {
        MinimapLayout.scroll(from: offset, toShow: y, viewHeight: view, contentHeight: content)
    }
    #expect(s(100, 400) == 100)
    #expect(s(100, 690) == 150)
    #expect(s(100, 110) == 50)
    #expect(s(100, 1999) == 1400)
    #expect(s(100, 0) == 0)
    #expect(s(30, 100, 600, 500) == 0)
}

// MARK: Readable metrics, for the zoomed view

/// Made-up proportional widths: wide letters, narrow ones, and a width of at least 4.
private let readable = MinimapLayout.Metrics(
    lineHeight: 26, barHeight: 22, space: 5, inset: 28,
    measure: { $0.unicodeScalars.reduce(0) { $0 + CGFloat(4 + Int($1.value) % 7) } })
private let wide: CGFloat = 620

private let mixed = chapter(
    "M",
    [
        "one two three four five six seven eight nine ten eleven twelve | thirteen fourteen fifteen sixteen seventeen",
        "Name: Kim Dokja\nAge: 28 and a long tail of words that has to wrap around the card at least once or twice more",
        "after the card come a few more plain words to close | the chapter",
    ], cards: [1])

@Test func readableStripKeepsEveryWordInsideTheMargins() {
    for c in [long, mixed] {
        let layout = MinimapLayout(chapter: c, width: wide, metrics: readable)
        for i in c.tokens.indices {
            for r in layout.rects(ofToken: i) {
                #expect(r.minX >= 28 && r.maxX <= wide - 28)
                #expect(r.minY >= 28 && r.maxY <= layout.height)
            }
        }
        #expect(layout.rects(ofToken: 0)[0].height == 22)
    }
}

@Test func readableWordsReadInOrderWithoutOverlap() {
    for c in [long, mixed] {
        let layout = MinimapLayout(chapter: c, width: wide, metrics: readable)
        let all = c.tokens.indices.flatMap { layout.rects(ofToken: $0) }
        for (a, b) in zip(all, all.dropFirst()) {
            #expect(b.minY > a.minY || (b.minY == a.minY && b.minX > a.minX))
        }
        for (n, a) in all.enumerated() { for b in all[(n + 1)...] where a.intersects(b) { Issue.record("overlap") } }
    }
}

@Test func readableWordsAreAsWideAsTheirText() {
    let layout = MinimapLayout(chapter: long, width: wide, metrics: readable)
    for i in [0, 1, 7, 100] {
        #expect(layout.rects(ofToken: i)[0].width == readable.measure(long.tokens[i].text))
    }
    // One space between neighbours on a line.
    let (a, b) = (layout.rects(ofToken: 0)[0], layout.rects(ofToken: 1)[0])
    #expect(b.minX - a.maxX == 5)
}

@Test func readableBandAndPickingStillWork() {
    let layout = MinimapLayout(chapter: long, width: wide, metrics: readable)
    let mine = long.range(ofParagraph: 37)
    let band = layout.band(ofToken: mine.lowerBound + 2)
    #expect(band.minX == 0 && band.width == wide)
    for i in long.tokens.indices {
        for r in layout.rects(ofToken: i) {
            if mine.contains(i) { #expect(band.contains(r)) } else { #expect(!band.intersects(r)) }
            #expect(layout.token(at: CGPoint(x: r.midX, y: r.midY)) == i)
        }
    }
    let w = words(long)
    #expect(layout.token(at: CGPoint(x: -50, y: -50)) == w.first)
    #expect(layout.token(at: CGPoint(x: 5000, y: layout.height + 500)) == w.last)
}

@Test func tokensInALineBandMatchABruteForceScan() {
    var rng = SystemRandomNumberGenerator()
    for c in [long, mixed] {
        let layout = MinimapLayout(chapter: c, width: wide, metrics: readable)
        for _ in 0..<50 {
            let a = CGFloat.random(in: -40...layout.height + 40, using: &rng)
            let b = a + CGFloat.random(in: 0...400, using: &rng)
            let hit = c.tokens.indices.filter { i in
                layout.rects(ofToken: i).contains { $0.maxY > a && $0.minY < b }
            }
            let expected = hit.isEmpty ? nil : hit.first!..<hit.last! + 1
            let got = layout.tokens(inLinesFrom: a, to: b)
            if let expected { #expect(got == expected, "band \(a)..<\(b)") } else { #expect(got.isEmpty) }
        }
    }
}

@Test func aCardsRectTextsJoinToItsWords() {
    let layout = MinimapLayout(chapter: mixed, width: wide, metrics: readable)
    let card = mixed.paragraphs[1].start
    let rects = layout.rects(ofToken: card)
    #expect(rects.count > 2)
    let joined = rects.indices.map { String(layout.text(ofToken: card, rect: $0)) }
    let expected = mixed.tokens[card].text.split(whereSeparator: { $0 == " " || $0 == "\n" })
    #expect(joined.joined(separator: " ").split(separator: " ") == expected)
    #expect(layout.text(ofToken: 0, rect: 0) == Substring(mixed.tokens[0].text))
    // Each line's text fits the rect drawn for it.
    for (n, r) in rects.enumerated() {
        let t = layout.text(ofToken: card, rect: n)
        let w = t.split(separator: " ").reduce(CGFloat(0)) { $0 + readable.measure(String($1)) }
            + CGFloat(max(t.split(separator: " ").count - 1, 0)) * 5
        #expect(abs(w - r.width) < 0.001)
    }
}

@Test func aBigChapterLaysOutQuickly() {
    let big = chapter("Big", (0..<7000).map { "word number \($0) goes here | and then on" })
    #expect(big.tokens.count > 50_000)
    let start = ContinuousClock.now
    let layout = MinimapLayout(chapter: big, width: wide, metrics: readable)
    let ms = (ContinuousClock.now - start) / .milliseconds(1)
    print("layout of \(big.tokens.count) tokens: \(ms) ms")
    #expect(layout.height > 1000)
    // 60 ms is the budget in release; a debug build runs this about 25 times slower.
    #if DEBUG
        #expect(ms < 600)
    #else
        #expect(ms < 60)
    #endif
}
