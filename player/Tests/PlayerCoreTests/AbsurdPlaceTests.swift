import Foundation
import Testing

@testable import PlayerCore

// A place comes from progress.json, which can be edited by hand. Whatever numbers it holds, the player must land on a real word.

private func place(chapter: String = "0", paragraph: String = "0", word: String = "0") throws -> Position {
    let json = #"{"chapter":\#(chapter),"chapterTitle":"Long","paragraph":\#(paragraph),"word":\#(word),"hash":"x","context":["word","number","goes","here"]}"#
    return try JSONDecoder().decode(Position.self, from: Data(json.utf8))
}

private func landing(_ p: Position) -> (chapter: Int, token: Int)? {
    p.resolve(in: info([long, long]), load: { $0 >= 0 && $0 < 2 ? long : nil })
}

private func expectReal(_ found: (chapter: Int, token: Int)?) {
    #expect(found != nil)
    guard let found else { return }
    #expect((0..<2).contains(found.chapter))
    #expect((0..<long.tokens.count).contains(found.token))
}

@Test func aHugeChapterNumberResolvesToTheNearestChapter() throws {
    let found = landing(try place(chapter: "9223372036854775807"))
    expectReal(found)
    #expect(found?.chapter == 1)
}

@Test func aNegativeChapterNumberResolvesToTheFirst() throws {
    let found = landing(try place(chapter: "-9223372036854775808"))
    expectReal(found)
    #expect(found?.chapter == 0)
}

@Test func anAbsurdParagraphNumberDoesntCrash() throws {
    expectReal(landing(try place(paragraph: "-9223372036854775808")))
    expectReal(landing(try place(paragraph: "9223372036854775807")))
}

@Test func anAbsurdWordNumberDoesntCrash() throws {
    expectReal(landing(try place(word: "9223372036854775807")))
    expectReal(landing(try place(word: "-9223372036854775808")))
}
