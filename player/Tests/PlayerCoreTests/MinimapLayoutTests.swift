import CoreGraphics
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
