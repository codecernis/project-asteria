import Foundation
import Testing

@testable import PlayerCore

// Files that are damaged or can't be read: nothing of the reader's may be lost, and no pack may crash the app.

private var fm: FileManager { .default }

private struct Home {
    let root = fm.temporaryDirectory.appending(path: "asteria-damage-\(UUID())")
    init() throws { try fm.createDirectory(at: root, withIntermediateDirectories: true) }
    func file(_ name: String) -> URL { root.appending(path: name) }
    func put(_ text: String, _ name: String) throws { try Data(text.utf8).write(to: file(name)) }
    func text(_ name: String) throws -> String { try String(contentsOf: file(name), encoding: .utf8) }
    /// What every kept copy of a file holds.
    func copies(of name: String) throws -> [String] {
        try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("\(name).damaged") }.map(text).sorted()
    }
    func mode(_ bits: Int, _ name: String = "") throws {
        try fm.setAttributes([.posixPermissions: bits], ofItemAtPath: name.isEmpty ? root.path : file(name).path)
    }
    func remove() {
        try? mode(0o700)
        try? fm.removeItem(at: root)
    }
}

private let good = #"{"fraction":0.5,"position":{"chapter":3,"chapterTitle":"T","context":["a"],"hash":"h","paragraph":2,"word":1},"updated":1,"wpm":410}"#

@Test func aSecondDamagedFileDoesntReplaceTheFirstCopy() throws {
    let home = try Home()
    defer { home.remove() }
    for text in ["first {", "second {"] {
        try home.put(text, "progress.json")
        try home.put(text, "settings.json")
        var library = Library(root: home.root)
        try library.save(library.openProgress().value)
        try library.save(library.openSettings().value)
    }
    #expect(try home.copies(of: "progress") == ["first {", "second {"])
    #expect(try home.copies(of: "settings") == ["first {", "second {"])
}

@Test func openingTheSameDamagedFileTwiceKeepsOneCopy() throws {
    let home = try Home()
    defer { home.remove() }
    try home.put("{", "progress.json")
    var library = Library(root: home.root)
    #expect(library.openProgress().problem != nil)
    #expect(library.openProgress().problem != nil)
    #expect(try home.copies(of: "progress") == ["{"])
}

@Test func aFileThatCantBeReadIsNeverReplaced() throws {
    let home = try Home()
    defer { home.remove() }
    let places = #"{"places":{"b":\#(good)},"wpm":450}"#
    try home.put(places, "progress.json")
    try home.put(#"{"defaultWpm":420}"#, "settings.json")
    try home.mode(0, "progress.json")
    try home.mode(0, "settings.json")
    var library = Library(root: home.root)
    let (progress, settings) = (library.openProgress(), library.openSettings())
    #expect(progress.problem != nil && settings.problem != nil)
    // It may be readable again by the time something is saved. What was loaded is still empty.
    try home.mode(0o600, "progress.json")
    try home.mode(0o600, "settings.json")
    #expect(throws: (any Error).self) { try library.save(progress.value) }
    #expect(throws: (any Error).self) { try library.save(settings.value) }
    #expect(try home.text("progress.json") == places)
    #expect(try home.text("settings.json") == #"{"defaultWpm":420}"#)
    // Opening it again is the way out.
    #expect(library.openProgress().value.wpm == 450)
    try library.save(library.openProgress().value)
}

@Test func aDamagedFileThatCantBeCopiedIsNeverReplaced() throws {
    let home = try Home()
    defer { home.remove() }
    try home.put("{", "progress.json")
    try home.mode(0o500)
    var library = Library(root: home.root)
    let opened = library.openProgress()
    #expect(opened.problem != nil)
    try home.mode(0o700)
    #expect(throws: (any Error).self) { try library.save(opened.value) }
    #expect(try home.text("progress.json") == "{")
}

@Test func oneDamagedPlaceDoesntTakeTheOthers() throws {
    let home = try Home()
    defer { home.remove() }
    let text = #"{"minimapHidden":true,"places":{"bad":{"fraction":"x"},"good":\#(good)},"wpm":450}"#
    try home.put(text, "progress.json")
    var library = Library(root: home.root)
    let opened = library.openProgress()
    #expect(opened.value.places.keys.sorted() == ["good"])
    #expect(opened.value.places["good"]?.wpm == 410)
    #expect(opened.value.wpm == 450 && opened.value.minimapHidden == true)
    #expect(opened.problem != nil)
    #expect(try home.copies(of: "progress") == [text])
}

@Test func aFreshHomeAndAGoodFileHaveNoProblem() throws {
    let home = try Home()
    defer { home.remove() }
    var library = Library(root: home.root)
    #expect(library.openProgress().problem == nil && library.openSettings().problem == nil)
    try home.put(#"{"places":{"b":\#(good)},"wpm":450}"#, "progress.json")
    #expect(library.openProgress().problem == nil)
    #expect(try home.copies(of: "progress").isEmpty)
}

/// Looking at the files, as the library screen does, changes nothing on disk.
@Test func lookingAtADamagedFileWritesNothing() throws {
    let home = try Home()
    defer { home.remove() }
    try home.put("{", "progress.json")
    let library = Library(root: home.root)
    _ = library.access
    _ = library.loadProgress()
    _ = library.settings()
    #expect(try fm.contentsOfDirectory(atPath: home.root.path) == ["progress.json"])
}

// MARK: packs

private func decode(starts: [Int], _ tokens: [String]) throws -> Chapter {
    let paragraphs = starts.map { #"{"start":\#($0),"hash":"h"}"# }.joined(separator: ",")
    let json = #"{"format_version":1,"title":"t","paragraphs":[\#(paragraphs)],"tokens":[\#(tokens.joined(separator: ","))]}"#
    return try JSONDecoder().decode(Chapter.self, from: Data(json.utf8))
}

private func word(_ paragraph: Int, anchor: Int = 0, extra: String = "") -> String {
    #"["a","normal",\#(anchor),1,0,\#(paragraph),0\#(extra)]"#
}

@Test func aWholeChapterStillDecodes() throws {
    let c = try decode(starts: [0, 2], [word(0), word(0), word(1)])
    #expect(c.range(ofParagraph: 0) == 0..<2 && c.range(ofParagraph: 1) == 2..<3)
}

@Test func aChapterThatDoesntAddUpIsRefused() {
    let wrong: [(String, [Int], [String])] = [
        ("starts out of order", [2, 0], [word(0), word(0), word(1)]),
        ("a paragraph with no words", [0, 1, 1], [word(0), word(2)]),
        ("words before the first paragraph", [1], [word(0), word(0)]),
        ("a word in a paragraph that isn't there", [0], [word(7)]),
        ("a word in a negative paragraph", [0], [word(-1)]),
        ("a word in another paragraph's place", [0, 1], [word(1), word(0)]),
        ("a negative anchor", [0], [word(0, anchor: -1)]),
        ("one value too many", [0], [word(0, extra: ",9")]),
    ]
    for (what, starts, tokens) in wrong {
        #expect(throws: DecodingError.self, "\(what)") { try decode(starts: starts, tokens) }
    }
}

@Test func aChapterWhoseFirstParagraphStartsLateIsRefused() {
    let json = #"{"format_version":1,"title":"T","paragraphs":[{"start":2,"hash":"h"}],"tokens":[["a","normal",0,1,0,-1,0],["b","normal",0,1,0,-1,0],["c","normal",0,1,0,0,0]]}"#
    #expect(throws: (any Error).self) { try JSONDecoder().decode(Chapter.self, from: Data(json.utf8)) }
}
