import AppKit
import PlayerCore

extension SelfTest {
    /// Reads a book at 600 wpm, timing every word as `timing` does, while the real EPUBs in `--epubs` are imported
    /// as new books into the same library. Runs for as long as the imports take and at least 20 s.
    static func stressimport(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let importer = model.importer
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        guard let dir = value("--epubs"),
            case let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter({ $0.hasSuffix(".epub") }).sorted()
                .map({ URL(filePath: dir).appending(path: $0) }),
            !files.isEmpty, openBook(model), let reader = model.reader
        else {
            print("needs --epubs with EPUBs, and a book to read")
            return false
        }
        // Counted on disk: the app doesn't list the library again until you go back to it.
        func packs() -> Int {
            ((try? FileManager.default.contentsOfDirectory(atPath: model.library.booksFolder.path)) ?? []).filter { !$0.hasPrefix(".") }.count
        }
        let before = packs()
        check("the library starts with one generated book, open to read", before == 1 && model.screen == .reader)
        importer.doneSeconds = 0.5
        reader.changeSpeed(by: 600 - reader.wpm, CACurrentMediaTime())
        press(49)
        await wait(Reader.rampSeconds + 0.5)
        check("it is reading at 600 wpm", reader.playing && reader.wpm == 600)

        // The importing runs beside the measurement; these are when it began and ended.
        var began = 0.0, ended = 0.0
        var shown: [Double] = []
        shown.reserveCapacity(40_000)
        let start = Task {
            await wait(1)
            began = CACurrentMediaTime()
            importer.add(files)
            _ = await until(300) { packs() >= before + files.count && importer.runningProcessID == nil }
            ended = CACurrentMediaTime()
        }
        let held = await measure(model, reader, for: 20, wpm: 600, true, until: { ended > 0 }, observe: { shown.append($0) })
        await start.value
        let inside = shown.filter { $0 >= began && $0 <= ended }.count
        print(String(format: "  imports ran %.1f s (from %.1f s into the read); %d of %d words fell inside them", ended - began, began - (shown.first ?? began), inside, shown.count))
        check("drift under 1% and the strip marked every word (above)", held)
        check("some words fell inside the import: \(inside)", inside > 0)
        check("all \(files.count) were imported: \(packs() - before)", packs() == before + files.count)
        check("none failed", !importer.jobs.contains { if case .failed = $0.state { true } else { false } })
        check("the book being read is still the one open and playing", model.reader === reader && reader.playing)
        return ok
    }

    /// The broken files in `--bad`, dropped on the library like a person would. Each says why, plainly; nothing
    /// is left behind; the app still takes a good book after.
    static func stressbad(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let importer = model.importer
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        let expected = [
            "corrupt.epub": "This file is damaged.",
            "drm.epub": "This book is copy-protected (DRM), so it can't be imported.",
            "empty.epub": "This file is empty.",
            "no-text.epub": "This book has no readable chapters.",
            "not-an-epub.epub": "This isn't an EPUB.",
        ]
        guard let dir = value("--bad"), let window = app.window, let drop = window.contentView as? DropView else {
            print("needs --bad with the broken files")
            return false
        }
        let bad = expected.keys.sorted().map { URL(filePath: dir).appending(path: $0) }
        check("all five broken files are there", bad.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        let fm = FileManager.default
        // Where the compiler makes its scratch folders: TMPDIR, as Rust reads it (NSTemporaryDirectory ignores it).
        let temp = URL(filePath: ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp", directoryHint: .isDirectory)
        func leftovers() -> [String] { ((try? fm.contentsOfDirectory(atPath: temp.path)) ?? []).filter { $0.hasPrefix("speed-reader-") } }
        func hidden() -> [String] { ((try? fm.contentsOfDirectory(atPath: model.library.booksFolder.path)) ?? []).filter { $0.hasPrefix(".") } }
        print("  temp folder: \(temp.path)")
        check("the temp folder has no speed-reader-* to begin with", leftovers().isEmpty)
        importer.doneSeconds = 0.5
        await wait(0.3)

        for round in 1...2 {
            let drag = FakeDrag(bad, window: window)
            check("round \(round): a drag of broken files is welcome", drop.draggingEntered(drag) == .copy)
            check("round \(round): the drop is taken", drop.performDragOperation(drag))
            check("round \(round): the importer settles", await importerSettles(importer, 60))
            for file in bad {
                let name = file.lastPathComponent
                let job = importer.jobs.last { $0.file == file }
                print("    \(name): \(job.map { "\($0.state)" } ?? "no row")")
                check("round \(round): \(name) says \"\(expected[name]!)\"", job?.state == .failed(expected[name]!))
            }
            await wait(0.4)
            // On screen: the row's text is in the window.
            let shown = bad.filter { isOnScreen(expected[$0.lastPathComponent]!, in: window.contentView) }.count
            // Four rows show and the fifth scrolls; all five are in the tree.
            check("round \(round): the messages are on the screen (\(shown) of 5 found)", shown == 5)
            check("round \(round): nothing hidden in the books folder: \(hidden())", hidden().isEmpty)
            check("round \(round): no speed-reader-* left in the temp folder: \(leftovers())", leftovers().isEmpty)
            check("round \(round): no book was made", model.books.isEmpty && model.library.books().isEmpty)
            check("round \(round): no import still running", importer.runningProcessID == nil)
            for job in importer.jobs { importer.dismiss(job.id) }
        }

        // Still working: a good book goes in, opens and plays.
        let work = scratch("bad")
        let good = tinyEpub(title: "Speedreader Selftest After Bad", in: work)
        importer.add([good])
        check("a good book imports after them", await until(30) { model.books.count == 1 })
        _ = await importerSettles(importer)
        check("and its row says Added", importer.jobs.first?.state == .done || importer.jobs.isEmpty)
        if let book = model.books.first {
            model.open(book)
            press(49)
            check("it opens and plays", await until(2) { model.reader?.playing == true })
            await wait(1)
            check("and moves on", (model.reader?.index ?? 0) > 0)
            model.close()
        }
        await wait(0.5)
        check("nothing hidden at the end: \(hidden())", hidden().isEmpty)
        check("no speed-reader-* at the end: \(leftovers())", leftovers().isEmpty)
        let names = (try? fm.contentsOfDirectory(atPath: model.library.booksFolder.path)) ?? []
        check("the books folder holds only the good book: \(names)", names.count == 1)
        return ok
    }
}
