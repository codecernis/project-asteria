import AppKit
import PlayerCore

extension SelfTest {
    /// The whole-branch review's finds: a second copy, a book replaced by a later edition, and the library folder
    /// changed or missing during an import. Starts from an empty library.
    static func safety(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let importer = model.importer
        let fm = FileManager.default
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        let work = scratch("safety")
        model.ignoresFocus = true
        importer.doneSeconds = 0.3
        func add(_ file: URL, replacing: Bool = false) async {
            importer.add([file], replacing: replacing)
            _ = await importerSettles(importer)
            _ = await until(3) { !importer.jobs.contains { $0.state == .done } }
        }

        // A second copy on the same library leaves at once.
        let second = Process()
        let pipe = Pipe()
        second.executableURL = Bundle.main.executableURL
        second.arguments = ["-ApplePersistenceIgnoreState", "YES"]
        second.standardOutput = pipe
        second.standardError = FileHandle.nullDevice
        try? second.run()
        let left = await until(10) { !second.isRunning }
        if !left { second.terminate() }
        let said = String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
        check("a second copy on this library says so and quits", left && second.terminationStatus == 0 && said.contains("already open"))

        // A later edition replaces the book that is open: the strip and the zoom are the new text's.
        await add(tinyEpub(title: "Safety Book", in: work))
        guard let book = model.books.first else { return false }
        model.open(book)
        // The first open of the first book, before the word view has ever had a size.
        await wait(0.6)
        let shown = find(app.window.contentView!) {
            guard ($0 as AnyObject).accessibilityRole?() == .staticText else { return false }
            let get = NSSelectorFromString("accessibilityValue")
            return $0.responds(to: get) && "\($0.perform(get)?.takeUnretainedValue() ?? "" as NSString)".contains("walks slowly")
        }
        if let frame = (shown as AnyObject?)?.accessibilityFrame?() {
            let word = model.wordView
            let line = app.window.convertPoint(toScreen: word.convert(CGPoint(x: 0, y: word.centreY - word.fontSize * 1.05), to: nil)).y
            check("the text under the word starts \(Int(line - frame.maxY)) pt below the guide line", line - frame.maxY >= 5)
        } else {
            check("the text under the word is found", false)
        }
        if !model.minimapVisible { model.toggleMinimap() }
        _ = await until(2) { model.minimapView.layout != nil }
        let was = model.reader!.chapter.tokens.count
        check("the old edition has no word \(was + 50)", model.minimapView.layout?.rects(ofToken: was + 50).isEmpty == true)
        model.zoomVisible = true
        await add(tinyEpub(title: "Safety Book", in: work, paragraphs: 12), replacing: true)
        let now = model.reader!.chapter.tokens.count
        check("the open book is the new edition (\(was) words, then \(now))", now > was + 50)
        check("and the strip shows it", model.minimapView.layout?.rects(ofToken: was + 50).isEmpty == false)
        check("and the zoom on the old text is closed", !model.zoomVisible)

        // An edition with a prologue, reset before it's opened: the same chapter, not the same number.
        model.reader!.go(toChapter: 1)
        model.reader!.jump(to: 60)
        model.refresh()
        model.close()
        await add(tinyEpub(title: "Safety Book", in: work, paragraphs: 12, prologue: true), replacing: true)
        guard let edition = model.books.first(where: { $0.id == book.id }) else { return false }
        check("the new edition has a prologue", edition.chapters.count == 3)
        model.resetChapter(edition)
        check("Reset Chapter finds the chapter by its text", model.progress.places[book.id]?.position.chapter == 2)

        // The library folder changed while an import runs and two wait.
        let other = work.appending(path: "Other Library")
        try? fm.createDirectory(at: other, withIntermediateDirectories: true)
        let files = (1...3).map { tinyEpub(title: "Safety Move \($0)", in: work, chapters: 150) }
        importer.add(files)
        // Once it has named its book it has already read where the library is.
        check("an import is under way", await until(5) { importer.jobs.first?.bookID != nil && importer.jobs.first?.unfinished == true })
        let home = model.library.booksFolder
        model.useLibraryFolder(other)
        _ = await importerSettles(importer)
        check("all three books are in the new folder", await until(5) { model.books.count == 3 })
        check("and the old one has only what it had", (try? fm.contentsOfDirectory(atPath: home.path)) == [book.id])
        check("no row says it failed", !importer.jobs.contains { $0.needsYou })

        // The chosen folder goes missing: the row gives the reason.
        try? fm.removeItem(at: other)
        _ = await until(3) { importer.jobs.isEmpty }
        importer.add([files[0]])
        _ = await importerSettles(importer)
        let wanted = Importer.State.failed("Can't find the library folder \(other.path).")
        check("a missing folder is the reason given", importer.jobs.first?.state == wanted)
        check("and it isn't made again", !fm.fileExists(atPath: other.path))
        model.useLibraryFolder(nil)
        return ok
    }
}
