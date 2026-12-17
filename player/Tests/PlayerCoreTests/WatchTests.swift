import Foundation
import Testing

@testable import PlayerCore

private func folder() -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: "asteria-watch-\(UUID())")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Test func existingFilesAreNotNew() {
    var state = WatchState(seen: [:])
    state.adopt(["a.epub": "10-1"])
    #expect(state.look(["a.epub": "10-1"]).isEmpty)
    #expect(!state.isWaiting)
}

@Test func aFileIsHandedOverOnlyWhenTwoLooksAgree() {
    var state = WatchState(seen: [:])
    #expect(state.look(["a.epub": "10-1"], at: 0).isEmpty)
    #expect(state.isWaiting)
    // Still growing: the first look is forgotten.
    #expect(state.look(["a.epub": "20-2"], at: 1).isEmpty)
    #expect(state.look(["a.epub": "20-2"], at: 2) == ["a.epub"])
    #expect(state.seen["a.epub"] == "20-2")
    #expect(!state.isWaiting)
    // Once only.
    #expect(state.look(["a.epub": "20-2"], at: 3).isEmpty)
}

@Test func aFileThatChangesAfterwardsIsNewAgain() {
    var state = WatchState(seen: ["a.epub": "10-1"])
    #expect(state.look(["a.epub": "11-5"], at: 0).isEmpty)
    #expect(state.look(["a.epub": "11-5"], at: 1) == ["a.epub"])
}

@Test func twoLooksTooCloseTogetherProveNothing() {
    var state = WatchState(seen: [:])
    #expect(state.look(["a.epub": "10-1"], at: 0).isEmpty)
    // An event right after the first look: the file hasn't had time to grow, so it can't be called finished.
    #expect(state.look(["a.epub": "10-1"], at: 0.05).isEmpty)
    #expect(state.look(["a.epub": "10-1"], at: 0.5).isEmpty)
    #expect(state.look(["a.epub": "10-1"], at: 1.0) == ["a.epub"])
}

@Test func aGrowingFileRestartsTheClock() {
    var state = WatchState(seen: [:])
    _ = state.look(["a.epub": "10-1"], at: 0)
    #expect(state.look(["a.epub": "20-2"], at: 1).isEmpty)
    #expect(state.look(["a.epub": "20-2"], at: 1.5).isEmpty)
    #expect(state.look(["a.epub": "20-2"], at: 2) == ["a.epub"])
}

@Test func filesThatAreGoneAreDropped() {
    var state = WatchState(seen: ["a.epub": "10-1", "b.epub": "5-1"])
    _ = state.look(["a.epub": "10-1"])
    #expect(state.seen == ["a.epub": "10-1"])
    // Put back unchanged, it counts as new.
    #expect(state.look(["a.epub": "10-1", "b.epub": "5-1"], at: 0).isEmpty)
    #expect(state.look(["a.epub": "10-1", "b.epub": "5-1"], at: 1) == ["b.epub"])
}

@Test func aFileThatVanishesWhileWaitingIsForgotten() {
    var state = WatchState(seen: [:])
    _ = state.look(["a.epub": "10-1"], at: 0)
    _ = state.look([:], at: 1)
    #expect(!state.isWaiting)
    #expect(state.look(["a.epub": "10-1"], at: 2).isEmpty)
}

@Test func adoptingMarksEverythingSeenAndForgetsTheRest() {
    var state = WatchState(seen: ["old.epub": "1-1"])
    _ = state.look(["a.epub": "10-1"])
    state.adopt(["a.epub": "10-1", "b.epub": "7-3"])
    #expect(state.seen == ["a.epub": "10-1", "b.epub": "7-3"])
    #expect(!state.isWaiting)
}

@Test func unseenListsWhatALookWouldWatch() {
    let state = WatchState(seen: ["a.epub": "10-1"])
    #expect(state.unseen(["a.epub": "10-1", "b.epub": "1-1"]) == ["b.epub"])
}

@Test func scanKeepsTopLevelEpubsInAnyCase() throws {
    let dir = folder()
    for name in ["a.epub", "B.EPUB", "c.pdf", ".hidden.epub", "d.epub.part"] {
        try Data("x".utf8).write(to: dir.appending(path: name))
    }
    try FileManager.default.createDirectory(at: dir.appending(path: "sub"), withIntermediateDirectories: true)
    try Data("x".utf8).write(to: dir.appending(path: "sub/e.epub"))
    try FileManager.default.createDirectory(at: dir.appending(path: "Folder.epub"), withIntermediateDirectories: true)
    let found = try #require(WatchState.scan(dir))
    #expect(Set(found.keys) == ["a.epub", "B.EPUB"])
    #expect(found["a.epub"]?.hasPrefix("1-") == true)
}

@Test func scanOfAMissingFolderIsNil() {
    #expect(WatchState.scan(folder().appending(path: "gone")) == nil)
}

@Test func folderInsideAnother() {
    let lib = URL(filePath: "/tmp/a/Books", directoryHint: .isDirectory)
    #expect(Library.isInside(lib, lib))
    #expect(Library.isInside(URL(filePath: "/tmp/a/Books/more/deep"), lib))
    #expect(!Library.isInside(URL(filePath: "/tmp/a/Books2"), lib))
    #expect(!Library.isInside(URL(filePath: "/tmp/a"), lib))
}

@Test func aFolderNotMadeYetIsJudgedThroughSymlinks() throws {
    let real = folder()
    let link = FileManager.default.temporaryDirectory.appending(path: "asteria-link-\(UUID())")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
    #expect(Library.isInside(link.appending(path: "later/deeper"), real))
    #expect(Library.isInside(real.appending(path: "later"), link))
    #expect(!Library.isInside(link.appending(path: "x"), real.appending(path: "y")))
}

@Test func defaultFolderIsBooksInTheHome() {
    let root = folder()
    #expect(Library(root: root).defaultFolder.lastPathComponent == "books")
}
