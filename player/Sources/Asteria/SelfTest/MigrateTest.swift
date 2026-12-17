import AppKit
import PlayerCore

extension SelfTest {
    /// `--before DIR`: the app was just started with `ASTERIA_OLD_HOME` set, and DIR is an untouched copy of that
    /// home. Compares it with the library now open. `--failed` is for a move that was made to fail: the old home must
    /// be the one in use, with its message showing.
    static func migrate(_ app: AppDelegate) async -> Bool {
        let model = app.model
        guard let path = value("--before") else {
            print("usage: --selftest migrate --before DIR [--failed]")
            return false
        }
        let failed = args.contains("--failed")
        let before = Library(root: URL(filePath: path, directoryHint: .isDirectory))
        let now = model.library
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("\(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }

        if failed {
            let message = "Couldn't move your library, so Asteria is using the old one. It will try again next time."
            let old = ProcessInfo.processInfo.environment["ASTERIA_OLD_HOME"]
            check("the old home is the one open", old.map { Library.isInside(now.root, URL(filePath: $0)) && Library.isInside(URL(filePath: $0), now.root) } == true)
            check("the message is showing", model.problem == message)
            check("the old home can be written", FileManager.default.isWritableFile(atPath: now.root.path))
        }

        let oldBooks = before.books()
        let nowBooks = now.books()
        // Two empty libraries are equal, which proves nothing.
        check("\(oldBooks.count) books, now \(nowBooks.count)", !oldBooks.isEmpty && oldBooks.map(\.id) == nowBooks.map(\.id))

        let (was, has) = (before.loadProgress(), model.progress)
        func resumes(_ library: Library, _ book: BookInfo, _ progress: Library.Progress) -> (chapter: Int, token: Int, word: String)? {
            guard let place = progress.places[book.id],
                let spot = place.position.resolve(in: book, load: { try? library.chapter($0, of: book) }),
                let chapter = try? library.chapter(spot.chapter, of: book)
            else { return nil }
            return (spot.chapter, spot.token, chapter.tokens[spot.token].text)
        }
        /// What the reader would open at: the book's own speed, or the older shared one.
        func speed(_ book: BookInfo, _ progress: Library.Progress, _ defaultWpm: Int?) -> Int {
            let place = progress.places[book.id]
            return place?.wpm ?? (place != nil ? progress.wpm : defaultWpm ?? progress.wpm)
        }
        let (wasSettings, nowSettings) = (before.settings(), model.settings)
        for book in oldBooks {
            guard let other = nowBooks.first(where: { $0.id == book.id }) else {
                check("\(book.title) is in the library", false)
                continue
            }
            let (a, b) = (resumes(before, book, was), resumes(now, other, has))
            let same = a?.chapter == b?.chapter && a?.token == b?.token && a?.word == b?.word
            let wpmA = speed(book, was, wasSettings.defaultWpm)
            let wpmB = speed(other, has, nowSettings.defaultWpm)
            let where_ = b.map { "resumes at chapter \($0.chapter), word \($0.token) \"\($0.word)\"" } ?? "has no place"
            check(
                "\(book.title): \(other.chapters.count) chapters, \(where_), \(wpmB) wpm",
                same && book.chapters.count == other.chapters.count && wpmA == wpmB
                    && was.places[book.id] == has.places[book.id])
        }
        check("every reading place is the same (\(was.places.count))", was.places == has.places)
        check("the shared speed is \(was.wpm), now \(model.wpm)", was.wpm == model.wpm && was.wpm == has.wpm)
        check(
            "the minimap is \(model.minimapVisible ? "shown" : "hidden")",
            (!(was.minimapHidden ?? false)) == model.minimapVisible)

        let (a, b) = (wasSettings, nowSettings)
        check("default speed \(b.defaultWpm.map(String.init) ?? "none")", a.defaultWpm == b.defaultWpm)
        check("ramp up \(b.rampUp)", a.rampUp == b.rampUp)
        check("text scale \(b.textScale)", a.textScale == b.textScale)
        check("watched folder \(b.watchFolder == nil ? "none" : "set")", a.watchFolder == b.watchFolder)
        check("watching \(b.watching)", a.watching == b.watching)
        check("\(b.seen.count) files seen", a.seen == b.seen)
        check("all of the settings are equal", a == b)

        // A folder chosen inside the old home moved with it; any other is where it was; none is the new default.
        let custom = before.booksFolder != before.defaultFolder
        let folder: Bool
        if !custom {
            folder = Library.isInside(now.booksFolder, now.defaultFolder) && Library.isInside(now.defaultFolder, now.booksFolder)
        } else if let old = ProcessInfo.processInfo.environment["ASTERIA_OLD_HOME"], Library.isInside(before.booksFolder, URL(filePath: old)) {
            folder = Library.isInside(now.booksFolder, now.root)
        } else {
            folder = now.booksFolder == before.booksFolder
        }
        check("books folder is \(custom ? "the chosen one" : "the default")", folder)

        // `--import`: a made-up book imported now goes where the library is, not to a home the app isn't using.
        if args.contains("--import"), let home = ProcessInfo.processInfo.environment["ASTERIA_HOME"] {
            let importer = model.importer
            importer.doneSeconds = 0.3
            importer.add([tinyEpub(title: "Migration Fallback Book", in: scratch("migrate"))])
            _ = await importerSettles(importer)
            let id = importer.jobs.first?.bookID
            let landed = id.map { FileManager.default.fileExists(atPath: now.packFolder(of: $0).appending(path: "book.json").path) } ?? false
            check("the imported book is in \(now.booksFolder.lastPathComponent) of the library in use", landed)
            check("and the other home has none", !FileManager.default.fileExists(atPath: URL(filePath: home).appending(path: "books").path))
        }
        return ok
    }
}
