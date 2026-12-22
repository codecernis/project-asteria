import Foundation
import Testing

@testable import PlayerCore

private func home() -> URL {
    let root = FileManager.default.temporaryDirectory.appending(path: "asteria-\(UUID())")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func write(_ text: String, _ file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
}

/// A one-chapter pack, as the compiler writes it.
private func pack(_ id: String, title: String, in folder: URL, extra: String = "") throws {
    let book = #"{"format_version":1,"id":"\#(id)","title":"\#(title)","author":"A","chapters":[{"title":"One","words":3,"weight":3},{"title":"Two","words":3,"weight":9}]\#(extra)}"#
    try write(book, folder.appending(path: "\(id)/book.json"))
}

private func chapterJSON(_ title: String) -> String {
    #"{"format_version":1,"title":"\#(title)","paragraphs":[{"start":0,"hash":"h"}],"tokens":[["Go","normal",0,1,0,0,0],["on","normal",0,1,0,0,0]]}"#
}

// MARK: settings

@Test func settingsRoundTrip() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    #expect(library.settings() == Settings())
    var s = Settings()
    s.defaultWpm = 420
    s.rampUp = false
    s.textScale = 1.3
    s.watchFolder = "/Users/k/Drop é"
    s.watching = true
    s.seen = ["a.epub": "10-20"]
    try library.save(s)
    #expect(library.settings() == s)
}

@Test func settingsDefaults() {
    let s = Settings()
    #expect(s.defaultWpm == nil && s.rampUp && s.textScale == 1)
    #expect(s.watchFolder == nil && !s.watching && s.seen.isEmpty)
    #expect(Settings.textScales == 0.6...1.6)
    #expect(Settings.textStep == 0.1)
}

@Test func everyMissingKeyTakesItsDefaultAndUnknownKeysAreIgnored() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(#"{"watching":true,"future":[1,2]}"#, root.appending(path: "settings.json"))
    var expected = Settings()
    expected.watching = true
    #expect(Library(root: root).settings() == expected)
    try write("{}", root.appending(path: "settings.json"))
    #expect(Library(root: root).settings() == Settings())
}

@Test func anOutOfRangeTextScaleClamps() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(#"{"textScale":9}"#, root.appending(path: "settings.json"))
    #expect(Library(root: root).settings().textScale == 1.6)
    try write(#"{"textScale":0.1}"#, root.appending(path: "settings.json"))
    #expect(Library(root: root).settings().textScale == 0.6)
    var s = Settings()
    s.textScale = 5
    try Library(root: root).save(s)
    #expect(Library(root: root).settings().textScale == 1.6)
}

@Test func everySettingSurvivesTheFile() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    var s = Settings()
    s.pauses = .long
    s.cards = .wait
    s.stopsAtChapterEnd = true
    s.idleMinutes = 30
    s.theme = .paper
    s.font = .rounded
    s.guides = false
    s.keyHints = false
    s.wordOnly = true
    s.minimapLeft = true
    try Library(root: root).save(s)
    #expect(Library(root: root).settings() == s)
    // Each one differs from its default, so a key left out of the reading would show.
    let keys = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path: "settings.json"))) as! [String: Any]
    #expect(keys.count >= 13)
}

@Test func aChoiceThisVersionDoesntKnowTakesItsDefaultAndKeepsTheRest() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(#"{"theme":"solar","pauses":7,"cards":"wait","idleMinutes":-5,"watchFolder":"/x","guides":"no"}"#, root.appending(path: "settings.json"))
    var library = Library(root: root)
    let opened = library.openSettings()
    #expect(opened.problem == nil)
    #expect(opened.value.theme == .mocha && opened.value.pauses == .normal && opened.value.guides)
    #expect(opened.value.cards == .wait && opened.value.watchFolder == "/x" && opened.value.idleMinutes == 0)
}

// MARK: books folder

@Test func theBooksFolderDefaultsToBooksInTheHome() {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(Library(root: root).booksFolder.path == root.appending(path: "books").path)
}

@Test func aCustomBooksFolderIsReadWhenTheLibraryIsMade() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    let custom = root.appending(path: "Mes livres é/Tom & Co", directoryHint: .isDirectory)
    var library = Library(root: root)
    try library.setBooksFolder(custom)
    #expect(library.booksFolder.path == custom.path)
    #expect(Library(root: root).booksFolder.path == custom.path)
    try library.setBooksFolder(nil)
    #expect(library.booksFolder.path == root.appending(path: "books").path)
    #expect(Library(root: root).booksFolder.path == root.appending(path: "books").path)
    #expect(!FileManager.default.fileExists(atPath: root.appending(path: "library-folder").path))
}

@Test func theFolderFileToleratesNewlinesAndBlanks() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    try write("/tmp/some place/é\n", root.appending(path: "library-folder"))
    #expect(Library(root: root).booksFolder.path == "/tmp/some place/é")
    try write("  \n", root.appending(path: "library-folder"))
    #expect(Library(root: root).booksFolder.path == root.appending(path: "books").path)
    try write("", root.appending(path: "library-folder"))
    #expect(Library(root: root).booksFolder.path == root.appending(path: "books").path)
}

// MARK: access

@Test func aFreshHomeIsReady() {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(Library(root: root).access == .ready)
    #expect(Library(root: root.appending(path: "nothing-here")).access == .ready)
}

@Test func aGoneCustomFolderIsMissing() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    var library = Library(root: root)
    try library.setBooksFolder(root.appending(path: "gone"))
    #expect(library.access == .missing)
}

@Test func aGoneDefaultFolderIsMissingOnlyIfThereArePlaces() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    var progress = Library.Progress()
    try library.save(progress)
    #expect(library.access == .ready)
    let place = Position(chapter: 0, in: chapter("1", [a]), token: 0)
    progress.places["b"] = .init(position: place, fraction: 0, updated: Date(timeIntervalSince1970: 1))
    try library.save(progress)
    #expect(library.access == .missing)
    try FileManager.default.createDirectory(at: library.booksFolder, withIntermediateDirectories: true)
    #expect(library.access == .ready)
}

@Test func aFolderThatCannotBeWrittenIsReadOnlyAndStillLists() throws {
    let root = home()
    let library = Library(root: root)
    try pack("b1", title: "Book", in: library.booksFolder)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: library.booksFolder.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.booksFolder.path)
        try? FileManager.default.removeItem(at: root)
    }
    #expect(library.access == .readOnly)
    #expect(library.books().map(\.id) == ["b1"])
}

// MARK: books

@Test func booksFollowTheFolderAndSkipHiddenAndDamagedPacks() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    var library = Library(root: root)
    let custom = root.appending(path: "elsewhere", directoryHint: .isDirectory)
    try library.setBooksFolder(custom)
    try pack("b2", title: "Book 10", in: custom)
    try pack("b1", title: "Book 2", in: custom)
    try pack(".hidden", title: "Hidden", in: custom)
    try write("{", custom.appending(path: "bad/book.json"))
    try write("stray", custom.appending(path: "notes.txt"))
    try pack("old", title: "Elsewhere", in: root.appending(path: "books"))
    #expect(library.books().map(\.title) == ["Book 2", "Book 10"])
}

@Test func aPackCopiedInFinderIsNotASecondBook() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    try pack("b1", title: "Book", in: library.booksFolder)
    try FileManager.default.copyItem(at: library.packFolder(of: "b1"), to: library.booksFolder.appending(path: "b1 copy"))
    #expect(library.books().map(\.id) == ["b1"])
}

@Test func manyPacksKeepTheTitleOrder() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    for i in 1...60 { try pack("id\(i)", title: "Title \(i)", in: library.booksFolder) }
    #expect(library.books().map(\.title) == (1...60).map { "Title \($0)" })
}

@Test func theSourcePathIsReadWhenThereIsOne() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    try pack("a", title: "A", in: library.booksFolder, extra: #","source_path":"/Users/k/Books/a.epub""#)
    try pack("b", title: "B", in: library.booksFolder)
    let books = library.books()
    #expect(books.map(\.source) == ["/Users/k/Books/a.epub", nil])
}

@Test func packFolderAndCover() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    #expect(library.packFolder(of: "x").path == library.booksFolder.appending(path: "x").path)
    try pack("x", title: "X", in: library.booksFolder)
    #expect(library.cover(of: "x") == nil)
    try write("jpg", library.packFolder(of: "x").appending(path: "cover.jpg"))
    #expect(library.cover(of: "x")?.path == library.packFolder(of: "x").appending(path: "cover.jpg").path)
}

@Test func chaptersLoadFromTheBooksFolder() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    var library = Library(root: root)
    try library.setBooksFolder(root.appending(path: "elsewhere"))
    try pack("x", title: "X", in: library.booksFolder)
    try write(chapterJSON("One"), library.packFolder(of: "x").appending(path: "chapters/0000.json"))
    let book = try #require(library.books().first)
    #expect(try library.chapter(0, of: book).title == "One")
}

// MARK: places

@Test func aPlaceWithoutWpmDecodes() throws {
    let json = #"{"fraction":0.5,"position":{"chapter":3,"chapterTitle":"T","context":["a"],"hash":"h","paragraph":2,"word":1},"updated":1}"#
    let place = try JSONDecoder().decode(Library.Place.self, from: Data(json.utf8))
    #expect(place.wpm == nil)
    let own = Library.Place(position: place.position, fraction: 0.5, updated: place.updated, wpm: 350)
    let back = try JSONDecoder().decode(Library.Place.self, from: JSONEncoder().encode(own))
    #expect(back.wpm == 350)
}

@Test func startOfChapterIsItsFirstWordAtTheRightFraction() throws {
    let root = home()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    try pack("x", title: "X", in: library.booksFolder)
    try write(chapterJSON("One"), library.packFolder(of: "x").appending(path: "chapters/0000.json"))
    try write(chapterJSON("Two"), library.packFolder(of: "x").appending(path: "chapters/0001.json"))
    let book = try #require(library.books().first)
    let place = try #require(library.start(ofChapter: 1, of: book))
    #expect(place.position.chapter == 1)
    #expect(place.position.chapterTitle == "Two")
    #expect(place.position.paragraph == 0 && place.position.word == 0)
    #expect(place.fraction == book.fraction(chapter: 1, within: 0))
    #expect(place.fraction == 0.25)
    #expect(place.wpm == nil)
    #expect(library.start(ofChapter: 5, of: book) == nil)
    #expect(library.start(ofChapter: -1, of: book) == nil)
}
