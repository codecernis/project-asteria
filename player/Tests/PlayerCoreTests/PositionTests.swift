import Foundation
import Testing

@testable import PlayerCore

let a = "The first paragraph sets the scene for everyone"
let b = "Klein pinched his forehead and looked at the crimson moon"
let c = "Nobody in the room dared to speak a single word"

func resolved(_ p: Position, _ chapters: [Chapter]) -> (chapter: Int, word: String) {
    let r = reader(chapters, at: p)
    return (r.chapterIndex, r.token.text)
}

@Test func samePackSameWord() {
    let book = [chapter("1", [a, b, c])]
    let index = book[0].paragraphs[1].start + 4
    #expect(reader(book, at: Position(chapter: 0, in: book[0], token: index)).index == index)
}

/// Every word comes back to itself. The silent pause that ends a paragraph comes back to the word before it.
@Test func everyPlaceComesBackToItsWord() {
    let words = [a, b, c].enumerated().flatMap { p, text in
        text.split(separator: " ").map { Token(text: String($0), paragraph: p) } + [Token(text: "", tag: .pause, paragraph: p)]
    }
    let starts = (0..<3).map { p in Paragraph(start: words.firstIndex { $0.paragraph == p }!, hash: "h\(p)") }
    let book = [Chapter(title: "1", paragraphs: starts, tokens: words)]
    for (i, token) in words.enumerated() {
        let back = reader(book, at: Position(chapter: 0, in: book[0], token: i)).index
        #expect(back == (token.tag == .pause ? i - 1 : i), "token \(i)")
    }
}

@Test func paragraphMoved() {
    let old = chapter("1", ["Read at site", "Note", a, b, c])
    let p = Position(chapter: 0, in: old, token: old.paragraphs[3].start + 3)
    #expect(resolved(p, [chapter("1", [a, b, c])]).word == "forehead")
}

@Test func paragraphEdited() {
    let old = chapter("1", [a, b + " NOTE 1 removed later", c])
    let p = Position(chapter: 0, in: old, token: old.paragraphs[1].start + 8)
    #expect(resolved(p, [chapter("1", ["New opening line here", a, b, c])]).word == "crimson")
}

@Test func chapterMovedFarAway() {
    let fill = (0..<30).map { chapter("Filler \($0)", ["nothing to see in here \($0)"]) }
    let p = Position(chapter: 25, in: chapter("Moon", [a, b, c]), token: 10)
    let found = resolved(p, [chapter("Moon", [a, b, c])] + fill)
    #expect(found.chapter == 0)
}

@Test func chapterGone() {
    let p = Position(chapter: 99, in: chapter("Lost", [a, b]), token: 12)
    #expect(resolved(p, [chapter("1", [c])]).chapter == 0)
}

@Test func aShortLineDoesNotMatchInAnotherChapter() {
    let yes = "Yes"
    let old = chapter("Two", [a, yes, b])
    let p = Position(chapter: 1, in: old, token: old.paragraphs[1].start)
    let found = resolved(p, [chapter("One", [yes, c]), chapter("Two", [a, "Yes indeed", b])])
    #expect(found.chapter == 1)
}

@Test func progressRoundTripsAndDamageIsKept() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "asteria-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    #expect(library.loadProgress() == Library.Progress())
    #expect(library.books().isEmpty)
    var progress = Library.Progress()
    progress.wpm = 450
    progress.minimapHidden = true
    let place = Position(chapter: 0, in: chapter("1", [a]), token: 2)
    progress.places["b"] = .init(position: place, fraction: 0.5, updated: Date(timeIntervalSince1970: 1))
    try library.save(progress)
    #expect(library.loadProgress() == progress)
    try Data("{".utf8).write(to: root.appending(path: "progress.json"))
    #expect(library.loadProgress() == Library.Progress())
    #expect(FileManager.default.fileExists(atPath: root.appending(path: "progress.damaged.json").path))
}

@Test func aVersionOneProgressFileStillLoads() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "asteria-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let v1 = #"{"places":{"b":{"fraction":0.5,"position":{"chapter":3,"chapterTitle":"T","context":["a"],"hash":"h","paragraph":2,"word":1},"updated":1}},"wpm":400}"#
    try Data(v1.utf8).write(to: root.appending(path: "progress.json"))
    let progress = Library(root: root).loadProgress()
    #expect(progress.wpm == 400)
    #expect(progress.minimapHidden == nil)
    let place = try #require(progress.places["b"])
    #expect(place.fraction == 0.5)
    #expect(place.position.chapter == 3)
    #expect(place.position.paragraph == 2)
    #expect(place.position.word == 1)
    #expect(place.position.hash == "h")
    #expect(!FileManager.default.fileExists(atPath: root.appending(path: "progress.damaged.json").path))
}
