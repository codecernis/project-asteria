import Foundation
import Testing

@testable import PlayerCore

/// Two homes, a throwaway trash and a throwaway preferences domain, all under one temp folder.
private final class Rig {
    let base: URL
    let old: URL
    let new: URL
    let trash: URL
    /// An absolute path as a suite name keeps the plist there, in the temp folder, and out of ~/Library/Preferences.
    var newSuite: String { base.appending(path: "prefs-new").path }
    var oldSuite: String { base.appending(path: "prefs-old").path }
    /// Made only when a test asks: each suite makes a plist in ~/Library/Preferences.
    private var made: [String: UserDefaults] = [:]
    var defaults: UserDefaults { suite(newSuite) }
    var oldDefaults: UserDefaults { suite(oldSuite) }
    private func suite(_ name: String) -> UserDefaults {
        if let have = made[name] { return have }
        let fresh = UserDefaults(suiteName: name)!
        made[name] = fresh
        return fresh
    }
    /// What `discard` was asked to remove, and whether the new home was already whole at the time.
    var discarded: [URL] = []
    var newWasWhole: [Bool] = []
    var failDiscard = false
    var afterCopy: ((URL) throws -> Void)?

    init() throws {
        let fm = FileManager.default
        base = fm.temporaryDirectory.appending(path: "asteria-migration-\(UUID())")
        old = base.appending(path: "old")
        new = base.appending(path: "new")
        trash = base.appending(path: "trash")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        try fm.createDirectory(at: trash, withIntermediateDirectories: true)
    }

    deinit {
        let fm = FileManager.default
        // A test that left a folder unreadable or a file locked must not leave it behind.
        // Remove the domains before the folder goes, so cfprefsd has nothing to write back.
        for name in made.keys {
            UserDefaults.standard.removePersistentDomain(forName: name)
            CFPreferencesAppSynchronize(name as CFString)
        }
        Migration.remove(base)
        // cfprefsd writes the emptied domains a moment later, into a folder it makes again.
        if !made.isEmpty {
            usleep(400_000)
            Migration.remove(base)
        }
    }

    var staging: URL { base.appending(path: "new.migrating") }
    var aside: URL { base.appending(path: "new.replaced") }

    func migration(preferences: Bool = false) -> Migration {
        var m = Migration(from: old, to: new)
        if preferences {
            m.oldPreferences = oldSuite
            m.preferences = defaults
        }
        m.discard = { [self] url in
            discarded.append(url)
            newWasWhole.append(FileManager.default.fileExists(atPath: new.appending(path: Migration.marker).path))
            if failDiscard { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.moveItem(at: url, to: trash.appending(path: UUID().uuidString))
        }
        m.afterCopy = afterCopy
        return m
    }

    /// Who has the old lock: true if a second descriptor in this process can take it, which is what the app does.
    func lockIsFree() -> Bool {
        let fd = open(old.appending(path: ".lock").path, O_CREAT | O_RDWR, 0o644)
        defer { close(fd) }
        return flock(fd, LOCK_EX | LOCK_NB) == 0
    }
}

private enum Entry: Equatable {
    case dir
    case link(String)
    case file(Data)
}

/// Every path under `root`, with what it is: kinds, symlink targets and bytes.
private func tree(_ root: URL, skipping: Set<String> = []) -> [String: Entry] {
    let fm = FileManager.default
    var out: [String: Entry] = [:]
    guard let names = try? fm.subpathsOfDirectory(atPath: root.path) else { return out }
    for name in names where !skipping.contains(name) {
        let path = root.appending(path: name).path
        let type = (try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
        if type == .typeSymbolicLink {
            out[name] = .link((try? fm.destinationOfSymbolicLink(atPath: path)) ?? "?")
        } else if type == .typeDirectory {
            out[name] = .dir
        } else {
            out[name] = .file((try? Data(contentsOf: URL(filePath: path))) ?? Data("unreadable".utf8))
        }
    }
    return out
}

private func write(_ data: Data, _ file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file)
}

private func write(_ text: String, _ file: URL) throws { try write(Data(text.utf8), file) }

/// A pack as the compiler writes it: book.json, two chapters, a cover.
private func pack(_ id: String, title: String = "A Book", in folder: URL) throws {
    let book = #"{"format_version":1,"id":"\#(id)","title":"\#(title)","author":"A","chapters":[{"title":"One","words":2,"weight":2},{"title":"Two","words":2,"weight":2}]}"#
    try write(book, folder.appending(path: "\(id)/book.json"))
    for n in 0...1 {
        let chapter = #"{"format_version":1,"title":"C\#(n)","paragraphs":[{"start":0,"hash":"h\#(n)"}],"tokens":[["Go","normal",0,1,0,0,0],["on","normal",0,1,0,0,0]]}"#
        try write(chapter, folder.appending(path: "\(id)/chapters/000\(n).json"))
    }
    try write(Data([0xFF, 0xD8, 0xFF, 0x00, 0x10, 0x20, 0xFF, 0xD9]), folder.appending(path: "\(id)/cover.jpg"))
}

/// An old home as v1.2 leaves it, plus an unknown file and a symlink.
private func fillOld(_ rig: Rig) throws {
    let old = rig.old
    try pack("aaaa", title: "First", in: old.appending(path: "books"))
    try pack("bbbb", title: "Second", in: old.appending(path: "books"))
    var progress = Library.Progress()
    progress.wpm = 310
    progress.minimapHidden = true
    let when = Date(timeIntervalSince1970: 1_700_000_000)
    for (n, id) in ["aaaa", "bbbb"].enumerated() {
        let place = Library.Place(
            position: Position(chapter: 0, chapterTitle: "One", paragraph: 0, word: n, hash: "h0", context: ["go", "on"]),
            fraction: 0.25 * Double(n + 1), updated: when, wpm: 380 + n * 20)
        progress.places[id] = place
    }
    try Library(root: old).save(progress)
    var settings = Settings()
    settings.defaultWpm = 410
    settings.rampUp = false
    settings.textScale = 1.3
    settings.watchFolder = "/Users/k/Drop"
    settings.watching = true
    settings.seen = ["a.epub": "10-20"]
    try Library(root: old).save(settings)
    try write("keep me", old.appending(path: "notes.txt"))
    try FileManager.default.createSymbolicLink(atPath: old.appending(path: "link").path, withDestinationPath: "settings.json")
    try write("", old.appending(path: ".lock"))
    try write("junk", old.appending(path: ".DS_Store"))
}

private let ignored: Set<String> = [".lock", ".DS_Store"]

extension Position {
    fileprivate init(chapter: Int, chapterTitle: String, paragraph: Int, word: Int, hash: String, context: [String]) {
        self = try! JSONDecoder().decode(
            Position.self,
            from: JSONSerialization.data(withJSONObject: [
                "chapter": chapter, "chapterTitle": chapterTitle, "paragraph": paragraph, "word": word, "hash": hash,
                "context": context,
            ]))
    }
}

// MARK: the move

@Test func everythingArrivesByteForByte() throws {
    let rig = try Rig()
    try fillOld(rig)
    let before = tree(rig.old, skipping: ignored)
    #expect(before["link"] == .link("settings.json"))
    let outcome = rig.migration().run()
    #expect(outcome == .moved(books: 2))
    var after = tree(rig.new)
    #expect(after.removeValue(forKey: Migration.marker) != nil)
    #expect(after == before)
    let progress = Library(root: rig.new).loadProgress()
    #expect(progress.places["bbbb"]?.wpm == 400 && progress.places["aaaa"]?.wpm == 380)
    #expect(progress.minimapHidden == true && progress.wpm == 310)
    #expect(Library(root: rig.new).settings().seen == ["a.epub": "10-20"])
    #expect(Library(root: rig.new).books().count == 2)
}

@Test func theOldHomeGoesToTheTrashOnlyAfterTheCopy() throws {
    let rig = try Rig()
    try fillOld(rig)
    let before = tree(rig.old, skipping: ignored)
    #expect(rig.migration().run() == .moved(books: 2))
    #expect(rig.discarded == [rig.old])
    #expect(rig.newWasWhole == [true])
    #expect(!FileManager.default.fileExists(atPath: rig.old.path))
    // Whole in the trash, nothing lost.
    let kept = try FileManager.default.contentsOfDirectory(at: rig.trash, includingPropertiesForKeys: nil)
    #expect(kept.count == 1)
    var trashed = tree(try #require(kept.first))
    trashed.removeValue(forKey: ".lock")
    trashed.removeValue(forKey: ".DS_Store")
    #expect(trashed == before)
}

@Test func aSecondRunMovesNothing() throws {
    let rig = try Rig()
    try fillOld(rig)
    #expect(rig.migration().run() == .moved(books: 2))
    let done = tree(rig.new)
    // The old app comes back and writes somewhere else.
    try write("{}", rig.old.appending(path: "progress.json"))
    try pack("cccc", in: rig.old.appending(path: "books"))
    let again = tree(rig.old)
    #expect(rig.migration().run() == .alreadyDone)
    #expect(tree(rig.old) == again)
    #expect(tree(rig.new) == done)
    #expect(rig.discarded == [rig.old])
}

enum Spoil: CaseIterable { case changed, missing, added }

@Test(arguments: Spoil.allCases) private func aSpoiledCopyKeepsTheOldHome(_ spoil: Spoil) throws {
    let rig = try Rig()
    try fillOld(rig)
    let before = tree(rig.old)
    rig.afterCopy = { staging in
        let chapter = staging.appending(path: "books/aaaa/chapters/0001.json")
        switch spoil {
        case .changed:
            var bytes = try Data(contentsOf: chapter)
            bytes[bytes.count / 2] ^= 1
            try bytes.write(to: chapter)
        case .missing: try FileManager.default.removeItem(at: chapter)
        case .added: try Data("x".utf8).write(to: staging.appending(path: "books/aaaa/stray"))
        }
    }
    guard case .failed(let why) = rig.migration().run() else { Issue.record("expected a failure"); return }
    #expect(!why.isEmpty && !why.contains("\n"))
    #expect(tree(rig.old) == before)
    #expect(!FileManager.default.fileExists(atPath: rig.new.path))
    #expect(!FileManager.default.fileExists(atPath: rig.staging.path))
    #expect(rig.discarded.isEmpty)
    // The lock is let go, or the app opening the old home next would lock itself out.
    #expect(rig.lockIsFree())
}

@Test func aSpoiledSettingsFileIsCaught() throws {
    let rig = try Rig()
    try fillOld(rig)
    rig.afterCopy = { staging in try Data("{}".utf8).write(to: staging.appending(path: "settings.json")) }
    guard case .failed = rig.migration().run() else { Issue.record("expected a failure"); return }
    #expect(rig.discarded.isEmpty && !FileManager.default.fileExists(atPath: rig.new.path))
}

@Test func aRetryAfterAFailureWorks() throws {
    let rig = try Rig()
    try fillOld(rig)
    let before = tree(rig.old, skipping: ignored)
    rig.afterCopy = { _ in throw CocoaError(.fileWriteOutOfSpace) }
    guard case .failed = rig.migration().run() else { Issue.record("expected a failure"); return }
    rig.afterCopy = nil
    #expect(rig.migration().run() == .moved(books: 2))
    var after = tree(rig.new)
    after.removeValue(forKey: Migration.marker)
    #expect(after == before)
}

@Test func anUnreadableOldFileKeepsTheOldHome() throws {
    let rig = try Rig()
    try fillOld(rig)
    let before = tree(rig.old)
    let chapter = rig.old.appending(path: "books/aaaa/chapters/0000.json")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: chapter.path)
    guard case .failed = rig.migration().run() else { Issue.record("expected a failure"); return }
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: chapter.path)
    #expect(tree(rig.old) == before)
    #expect(!FileManager.default.fileExists(atPath: rig.new.path))
    #expect(!FileManager.default.fileExists(atPath: rig.staging.path))
    #expect(rig.discarded.isEmpty && rig.lockIsFree())
}

@Test func anUnreadableOldHomeKeepsIt() throws {
    let rig = try Rig()
    try fillOld(rig)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: rig.old.path)
    let outcome = rig.migration().run()
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: rig.old.path)
    guard case .failed = outcome else { Issue.record("expected a failure, got \(outcome)"); return }
    #expect(rig.discarded.isEmpty && !FileManager.default.fileExists(atPath: rig.new.path))
}

@Test func aDestinationThatCantBeWrittenKeepsTheOldHome() throws {
    let rig = try Rig()
    try fillOld(rig)
    let before = tree(rig.old)
    // As a full disk would: the copy can't be made.
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: rig.base.path)
    let outcome = rig.migration().run()
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: rig.base.path)
    guard case .failed(let why) = outcome else { Issue.record("expected a failure, got \(outcome)"); return }
    #expect(!why.contains("\n"))
    #expect(tree(rig.old) == before && rig.discarded.isEmpty && rig.lockIsFree())
}

@Test func aLeftoverHalfCopyIsThrownAway() throws {
    let rig = try Rig()
    try fillOld(rig)
    try write("half", rig.staging.appending(path: "books/zzzz/book.json"))
    #expect(rig.migration().run() == .moved(books: 2))
    #expect(!FileManager.default.fileExists(atPath: rig.staging.path))
    #expect(!FileManager.default.fileExists(atPath: rig.new.appending(path: "books/zzzz").path))
}

@Test func aFailedDiscardStillCountsAsMoved() throws {
    let rig = try Rig()
    try fillOld(rig)
    let before = tree(rig.old, skipping: ignored)
    rig.failDiscard = true
    #expect(rig.migration().run() == .moved(books: 2))
    var after = tree(rig.new)
    after.removeValue(forKey: Migration.marker)
    #expect(after == before)
    #expect(tree(rig.old, skipping: ignored) == before)
}

@Test func theOldAppBeingOpenStopsIt() throws {
    let rig = try Rig()
    try fillOld(rig)
    let before = tree(rig.old)
    let fd = open(rig.old.appending(path: ".lock").path, O_RDWR)
    #expect(flock(fd, LOCK_EX | LOCK_NB) == 0)
    #expect(rig.migration().run() == .oldAppOpen)
    #expect(tree(rig.old) == before)
    #expect(!FileManager.default.fileExists(atPath: rig.new.path))
    #expect(!FileManager.default.fileExists(atPath: rig.staging.path) && rig.discarded.isEmpty)
    // Once it is quit, the next launch goes through.
    close(fd)
    #expect(rig.migration().run() == .moved(books: 2))
}

@Test func anEmptyOldHomeThatIsOpenStopsItToo() throws {
    // The open app could save its first place after we wrote the marker, and it would never come across.
    let rig = try Rig()
    try write("", rig.old.appending(path: ".lock"))
    let fd = open(rig.old.appending(path: ".lock").path, O_RDWR)
    defer { close(fd) }
    #expect(flock(fd, LOCK_EX | LOCK_NB) == 0)
    #expect(rig.migration().run() == .oldAppOpen)
    #expect(!FileManager.default.fileExists(atPath: rig.new.path))
}

// MARK: nothing to move

@Test(arguments: [false, true]) private func nothingToMoveStillLeavesTheMarker(_ junk: Bool) throws {
    let rig = try Rig()
    if junk {
        try write("", rig.old.appending(path: ".lock"))
        try write("x", rig.old.appending(path: ".DS_Store"))
    }
    #expect(rig.migration().run() == .nothingToMove)
    #expect(FileManager.default.fileExists(atPath: rig.new.appending(path: Migration.marker).path))
    #expect(rig.migration().run() == .alreadyDone)
    #expect(rig.discarded.isEmpty)
}

@Test func nothingToMoveKeepsWhatIsAlreadyInTheNewHome() throws {
    let rig = try Rig()
    try pack("aaaa", in: rig.new.appending(path: "books"))
    let before = tree(rig.new)
    #expect(rig.migration().run() == .nothingToMove)
    var after = tree(rig.new)
    after.removeValue(forKey: Migration.marker)
    #expect(after == before)
}

// MARK: the new home already has things

@Test func packsImportedBeforeTheFirstLaunchWin() throws {
    let rig = try Rig()
    try fillOld(rig)
    // `asteria-book` made the new home: a newer "aaaa", a pack of its own, and a lock.
    try pack("aaaa", title: "First, newer", in: rig.new.appending(path: "books"))
    try write("new only", rig.new.appending(path: "books/aaaa/extra.txt"))
    try pack("nnnn", title: "Only here", in: rig.new.appending(path: "books"))
    try write("", rig.new.appending(path: ".lock"))
    let newer = tree(rig.new.appending(path: "books/aaaa"))
    let only = tree(rig.new.appending(path: "books/nnnn"))
    let oldB = tree(rig.old.appending(path: "books/bbbb"))
    #expect(rig.migration().run() == .moved(books: 3))
    // The new home it replaced goes to the trash too, then the old one.
    #expect(rig.discarded == [rig.aside, rig.old])
    #expect(tree(rig.new.appending(path: "books/aaaa")) == newer)
    #expect(tree(rig.new.appending(path: "books/nnnn")) == only)
    #expect(tree(rig.new.appending(path: "books/bbbb")) == oldB)
    // Nothing from either home is left in a pile next to the new one but the trash.
    #expect(!FileManager.default.fileExists(atPath: rig.staging.path))
    #expect(Library(root: rig.new).loadProgress().places.count == 2)
}

@Test(arguments: ["progress.json", "settings.json", "notes.txt", "anything"]) private func placesAlreadyInTheNewHomeStopIt(_ name: String) throws {
    let rig = try Rig()
    try fillOld(rig)
    let beforeOld = tree(rig.old)
    try write("their place", rig.new.appending(path: name))
    let beforeNew = tree(rig.new)
    guard case .failed = rig.migration().run() else { Issue.record("expected a failure"); return }
    #expect(tree(rig.old) == beforeOld && tree(rig.new) == beforeNew)
    #expect(rig.discarded.isEmpty && !FileManager.default.fileExists(atPath: rig.staging.path) && rig.lockIsFree())
}

@Test func aHomeSetAsideByACrashComesBack() throws {
    // Died between moving the new home aside and putting the copy in its place.
    let rig = try Rig()
    try fillOld(rig)
    try pack("nnnn", title: "Only here", in: rig.aside.appending(path: "books"))
    let only = tree(rig.aside.appending(path: "books/nnnn"))
    #expect(rig.migration().run() == .moved(books: 3))
    #expect(tree(rig.new.appending(path: "books/nnnn")) == only)
}

// MARK: the custom library folder

private func shelf(_ rig: Rig, at folder: URL) throws {
    try pack("sss1", title: "On the shelf", in: folder)
}

@Test func aCustomFolderIsCarriedAndNotTouched() throws {
    let rig = try Rig()
    let drive = rig.base.appending(path: "drive/Books")
    try shelf(rig, at: drive)
    try write(drive.path, rig.old.appending(path: "library-folder"))
    try write("{}", rig.old.appending(path: "progress.json"))
    let shelfBefore = tree(rig.base.appending(path: "drive"))
    #expect(rig.migration().run() == .moved(books: 1))
    #expect(tree(rig.base.appending(path: "drive")) == shelfBefore)
    #expect(try Data(contentsOf: rig.new.appending(path: "library-folder")) == Data(drive.path.utf8))
    #expect(Library(root: rig.new).booksFolder.path == drive.path)
    #expect(!FileManager.default.fileExists(atPath: rig.new.appending(path: "books").path))
}

@Test func aMissingCustomFolderIsStillCarried() throws {
    let rig = try Rig()
    let gone = "/Volumes/Unplugged-\(UUID())/Books"
    try write(gone + "\n", rig.old.appending(path: "library-folder"))
    try write("{}", rig.old.appending(path: "progress.json"))
    #expect(rig.migration().run() == .moved(books: 0))
    // Its bytes, newline and all.
    #expect(try Data(contentsOf: rig.new.appending(path: "library-folder")) == Data((gone + "\n").utf8))
    #expect(Library(root: rig.new).access == .missing)
    #expect(!FileManager.default.fileExists(atPath: gone))
}

@Test func aCustomFolderInsideTheOldHomeFollowsIt() throws {
    let rig = try Rig()
    try pack("sss1", title: "On the shelf", in: rig.old.appending(path: "Shelf/Sci-fi"))
    try write(rig.old.appending(path: "Shelf/Sci-fi").path, rig.old.appending(path: "library-folder"))
    try write("{}", rig.old.appending(path: "progress.json"))
    #expect(rig.migration().run() == .moved(books: 1))
    let now = Library(root: rig.new)
    #expect(now.booksFolder.path == rig.new.appending(path: "Shelf/Sci-fi").path)
    #expect(now.books().map(\.id) == ["sss1"])
    #expect(now.access == .ready)
}

@Test func aCustomFolderThatIsTheOldBooksFolderFollowsIt() throws {
    let rig = try Rig()
    try pack("sss1", in: rig.old.appending(path: "books"))
    try write(rig.old.appending(path: "books").path, rig.old.appending(path: "library-folder"))
    #expect(rig.migration().run() == .moved(books: 1))
    #expect(Library(root: rig.new).booksFolder.path == rig.new.appending(path: "books").path)
}

@Test func aCustomFolderNamedByAnAliasPathInsideTheOldHomeFollowsIt() throws {
    // /var and /private/var are the same place; the setting may spell it either way.
    let rig = try Rig()
    try pack("sss1", in: rig.old.appending(path: "Shelf"))
    let real = rig.old.appending(path: "Shelf").resolvingSymlinksInPath()
    try write(real.path, rig.old.appending(path: "library-folder"))
    #expect(rig.migration().run() == .moved(books: 1))
    #expect(Library(root: rig.new).books().map(\.id) == ["sss1"])
}

// MARK: preferences

@Test func preferencesAreCarriedButNotOverwritten() throws {
    let rig = try Rig()
    try fillOld(rig)
    let old = rig.oldDefaults
    old.set(1, forKey: "carried")
    old.set("theirs", forKey: "both")
    old.set(["a", "b"], forKey: "list")
    old.set(true, forKey: "flag")
    rig.defaults.set("mine", forKey: "both")
    #expect(rig.migration(preferences: true).run() == .moved(books: 2))
    #expect(rig.defaults.integer(forKey: "carried") == 1)
    #expect(rig.defaults.string(forKey: "both") == "mine")
    #expect(rig.defaults.stringArray(forKey: "list") == ["a", "b"])
    #expect(rig.defaults.bool(forKey: "flag"))
    // The old plist is only touched when the preferences are the real ones.
    #expect(rig.discarded == [rig.old])
}

@Test func withoutOldPreferencesNothingIsCarried() throws {
    let rig = try Rig()
    try fillOld(rig)
    rig.oldDefaults.set(1, forKey: "carried")
    #expect(rig.migration(preferences: false).run() == .moved(books: 2))
    #expect(rig.defaults.object(forKey: "carried") == nil)
}

// MARK: the lock, with and without a lock file

@Test func aHomeWithNoLockFileIsLockedAnyway() throws {
    // v1.1 never made a .lock, and the real home has none.
    let rig = try Rig()
    try pack("aaaa", in: rig.old.appending(path: "books"))
    var held: Bool?
    // Weak, or the rig and its closure keep each other alive and the folder is never removed.
    rig.afterCopy = { [weak rig] _ in held = rig.map { !$0.lockIsFree() } }
    #expect(rig.migration().run() == .moved(books: 1))
    #expect(held == true)
}

@Test func twoRunsAtOnceNeverLoseOrFail() throws {
    var moved = 0
    for _ in 0..<60 {
        let rig = try Rig()
        try pack("aaaa", in: rig.old.appending(path: "books"))
        try write("{\"wpm\":300,\"places\":{}}", rig.old.appending(path: "progress.json"))
        let before = tree(rig.old)
        let results = Results()
        DispatchQueue.concurrentPerform(iterations: 2) { _ in
            var m = Migration(from: rig.old, to: rig.new)
            m.discard = { try FileManager.default.moveItem(at: $0, to: rig.trash.appending(path: UUID().uuidString)) }
            results.add(m.run())
        }
        let all = results.all
        #expect(all.filter { if case .moved = $0 { true } else { false } }.count == 1, "\(all)")
        #expect(all.allSatisfy { if case .failed = $0 { false } else { true } }, "\(all)")
        #expect(all.allSatisfy { $0 == .alreadyDone || $0 == .oldAppOpen || $0 == .moved(books: 1) }, "\(all)")
        var after = tree(rig.new)
        after.removeValue(forKey: Migration.marker)
        after.removeValue(forKey: ".lock")
        var wanted = before
        wanted.removeValue(forKey: ".lock")
        #expect(after == wanted)
        moved += 1
    }
    #expect(moved == 60)
}

private final class Results: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [Migration.Outcome] = []
    func add(_ outcome: Migration.Outcome) { lock.lock(); list.append(outcome); lock.unlock() }
    var all: [Migration.Outcome] { lock.lock(); defer { lock.unlock() }; return list }
}

// MARK: links

@Test func anOldHomeThatIsALinkIsFollowed() throws {
    let rig = try Rig()
    let real = rig.base.appending(path: "real-old")
    try pack("aaaa", in: real.appending(path: "books"))
    try FileManager.default.createSymbolicLink(atPath: rig.old.path, withDestinationPath: real.path)
    #expect(rig.migration().run() == .moved(books: 1))
    #expect(Library(root: rig.new).books().map(\.id) == ["aaaa"])
}

@Test func aBooksFolderLinkedIntoTheOldHomeStopsIt() throws {
    let rig = try Rig()
    try pack("aaaa", in: rig.old.appending(path: "Shelf"))
    try FileManager.default.createSymbolicLink(
        atPath: rig.old.appending(path: "books").path, withDestinationPath: rig.old.appending(path: "Shelf").path)
    let before = tree(rig.old, skipping: ignored)
    guard case .failed = rig.migration().run() else { Issue.record("expected a failure"); return }
    #expect(tree(rig.old, skipping: ignored) == before && rig.discarded.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: rig.new.path))
}

@Test func aBooksFolderLinkedOutsideStopsItWhenThereArePacksToMerge() throws {
    let rig = try Rig()
    let outside = rig.base.appending(path: "drive")
    try pack("aaaa", title: "Theirs", in: outside)
    try FileManager.default.createDirectory(at: rig.old, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(atPath: rig.old.appending(path: "books").path, withDestinationPath: outside.path)
    try pack("aaaa", title: "Newer", in: rig.new.appending(path: "books"))
    let (driveBefore, newBefore) = (tree(outside), tree(rig.new))
    guard case .failed = rig.migration().run() else { Issue.record("expected a failure"); return }
    #expect(tree(outside) == driveBefore && tree(rig.new) == newBefore && rig.discarded.isEmpty)
}

@Test func aBooksFolderLinkedOutsideIsFineWithNothingToMerge() throws {
    let rig = try Rig()
    let outside = rig.base.appending(path: "drive")
    try pack("aaaa", in: outside)
    try FileManager.default.createDirectory(at: rig.old, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(atPath: rig.old.appending(path: "books").path, withDestinationPath: outside.path)
    let before = tree(outside)
    // The count is Library.books(), which doesn't list through a linked books folder; the link and packs are what matter.
    guard case .moved = rig.migration().run() else { Issue.record("expected a move"); return }
    #expect(tree(outside) == before)
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: rig.new.appending(path: "books").path) == outside.path)
}

// MARK: the watched folder

@Test func aWatchedFolderInsideTheOldHomeFollowsIt() throws {
    let rig = try Rig()
    try pack("aaaa", in: rig.old.appending(path: "books"))
    try FileManager.default.createDirectory(at: rig.old.appending(path: "Drop"), withIntermediateDirectories: true)
    var settings = Settings()
    settings.watchFolder = rig.old.appending(path: "Drop").path
    settings.watching = true
    settings.defaultWpm = 400
    try Library(root: rig.old).save(settings)
    #expect(rig.migration().run() == .moved(books: 1))
    let now = Library(root: rig.new).settings()
    #expect(now.watchFolder == rig.new.appending(path: "Drop").path)
    #expect(now.watching && now.defaultWpm == 400)
}

@Test func aWatchedFolderOutsideIsLeftAlone() throws {
    let rig = try Rig()
    try pack("aaaa", in: rig.old.appending(path: "books"))
    var settings = Settings()
    settings.watchFolder = "/Volumes/Gone/Drop"
    try Library(root: rig.old).save(settings)
    let bytes = try Data(contentsOf: rig.old.appending(path: "settings.json"))
    #expect(rig.migration().run() == .moved(books: 1))
    #expect(try Data(contentsOf: rig.new.appending(path: "settings.json")) == bytes)
}

// MARK: packs that a chosen folder lacks

private func customHome(_ rig: Rig, folder: URL) throws {
    try write(folder.path, rig.old.appending(path: "library-folder"))
    try write("{}", rig.old.appending(path: "progress.json"))
}

@Test func packsInTheNewHomeReachTheChosenFolder() throws {
    let rig = try Rig()
    let drive = rig.base.appending(path: "drive/Books")
    try pack("sss1", title: "Theirs", in: drive)
    try pack("sss2", title: "Theirs", in: drive)
    try customHome(rig, folder: drive)
    try pack("sss2", title: "Mine, newer", in: rig.new.appending(path: "books"))
    try pack("nnnn", title: "Imported early", in: rig.new.appending(path: "books"))
    let kept = tree(drive.appending(path: "sss2"))
    let early = tree(rig.new.appending(path: "books/nnnn"))
    #expect(rig.migration().run() == .moved(books: 3))
    #expect(Library(root: rig.new).books().map(\.id).sorted() == ["nnnn", "sss1", "sss2"])
    #expect(tree(drive.appending(path: "nnnn")) == early)
    // Nothing in the chosen folder is replaced.
    #expect(tree(drive.appending(path: "sss2")) == kept)
}

@Test func packsStayInTheNewHomeWhenTheChosenFolderCantTakeThem() throws {
    for mode in ["missing", "readonly"] {
        let rig = try Rig()
        let drive = rig.base.appending(path: "drive/Books")
        if mode == "readonly" {
            try pack("sss1", in: drive)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: drive.path)
        }
        try customHome(rig, folder: drive)
        try pack("nnnn", in: rig.new.appending(path: "books"))
        let outcome = rig.migration().run()
        #expect(outcome == .moved(books: mode == "readonly" ? 1 : 0), "\(mode)")
        #expect(FileManager.default.fileExists(atPath: rig.new.appending(path: "books/nnnn/book.json").path), "\(mode)")
        #expect(!FileManager.default.fileExists(atPath: drive.appending(path: "nnnn").path), "\(mode)")
        if mode == "missing" { #expect(!FileManager.default.fileExists(atPath: drive.path)) }
    }
}

// MARK: a leftover that can't be removed

@Test func aLeftoverHalfCopyWithLockedThingsIsStillThrownAway() throws {
    let rig = try Rig()
    try fillOld(rig)
    let stuck = rig.staging.appending(path: "books/zzzz")
    try write("half", stuck.appending(path: "book.json"))
    try FileManager.default.createSymbolicLink(atPath: rig.staging.appending(path: "ln").path, withDestinationPath: rig.base.path)
    chflags(stuck.appending(path: "book.json").path, UInt32(UF_IMMUTABLE))
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: stuck.path)
    #expect(rig.migration().run() == .moved(books: 2))
    #expect(!FileManager.default.fileExists(atPath: rig.staging.path))
    #expect(!FileManager.default.fileExists(atPath: rig.new.appending(path: "books/zzzz").path))
    // The link was not followed: the folder it names is whole.
    #expect(FileManager.default.fileExists(atPath: rig.old.deletingLastPathComponent().path))
}

@Test func aFailedMoveWithLockedThingsInTheCopyDoesntBlockTheNext() throws {
    let rig = try Rig()
    try fillOld(rig)
    // Locked file and read-only folder in the copy, as copyItem keeps them.
    let locked = rig.old.appending(path: "books/aaaa/chapters/0000.json")
    chflags(locked.path, UInt32(UF_IMMUTABLE))
    defer { lchflags(locked.path, 0) }
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: rig.old.appending(path: "books/aaaa/chapters").path)
    rig.afterCopy = { _ in throw CocoaError(.fileWriteOutOfSpace) }
    guard case .failed = rig.migration().run() else { Issue.record("expected a failure"); return }
    #expect(!FileManager.default.fileExists(atPath: rig.staging.path))
    rig.afterCopy = nil
    #expect(rig.migration().run() == .moved(books: 2))
}

@Test func aSetAsideFolderInTheWayIsLeftAloneAndAnotherNameUsed() throws {
    let rig = try Rig()
    try fillOld(rig)
    try write("someone's", rig.aside.appending(path: "keep.txt"))
    try pack("nnnn", in: rig.new.appending(path: "books"))
    #expect(rig.migration().run() == .moved(books: 3))
    #expect(try String(contentsOf: rig.aside.appending(path: "keep.txt"), encoding: .utf8) == "someone's")
    #expect(FileManager.default.fileExists(atPath: rig.new.appending(path: "books/nnnn/book.json").path))
}

// MARK: launches that must not touch the real library

@Test func aTestLaunchWithoutAHomeOfItsOwnIsRefused() {
    let home = ["ASTERIA_HOME": "/tmp/x"]
    #expect(Migration.refusesLaunch(environment: [:], arguments: ["Asteria", "--selftest", "keys"]))
    #expect(Migration.refusesLaunch(environment: [:], arguments: ["Asteria", "--launch-log"]))
    #expect(Migration.refusesLaunch(environment: ["ASTERIA_OLD_HOME": "/tmp/old"], arguments: ["Asteria"]))
    #expect(!Migration.refusesLaunch(environment: home, arguments: ["Asteria", "--selftest", "keys"]))
    #expect(!Migration.refusesLaunch(environment: home.merging(["ASTERIA_OLD_HOME": "/tmp/o"]) { $1 }, arguments: ["Asteria"]))
    // An ordinary launch is the real one.
    #expect(!Migration.refusesLaunch(environment: [:], arguments: ["Asteria", "-ApplePersistenceIgnoreState", "YES"]))
}
