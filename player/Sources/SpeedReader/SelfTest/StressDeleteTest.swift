import AppKit
import PlayerCore

extension SelfTest {
    /// What the existing `delete` test misses: the open book deleted with the zoom open (held `m`), with a tap of
    /// `m` still pending, with the chapter list open, with Space held, and each of those while the book is being
    /// replaced. Only packs named `Speedreader Selftest ...` are made, so only they ever reach the Trash.
    static func stressdelete(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let importer = model.importer
        let fm = FileManager.default
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        let work = scratch("stressdelete")
        importer.doneSeconds = 0.2
        let epub = tinyEpub(title: "Speedreader Selftest Doomed", in: work, chapters: 8)
        let big = tinyEpub(title: "Speedreader Selftest Doomed Big", in: work, chapters: 300)

        func freshBook(_ file: URL) async -> BookInfo? {
            importer.add([file], replacing: true)
            guard await until(60, { model.books.count == 1 }) else { return nil }
            _ = await until(5) { importer.jobs.isEmpty && importer.runningProcessID == nil }
            return model.books.first
        }
        func clean(_ label: String, _ book: BookInfo, _ url: URL?) async {
            check("\(label): back on the library screen, nothing open", model.screen == .library && model.reader == nil)
            check("\(label): the zoom, the list and the `m` timer are all closed", !model.zoomVisible && !model.chapterListVisible && model.mapTimer == nil)
            check("\(label): the screen may sleep", !model.keepingAwake)
            check("\(label): it went to the Trash", url?.path.contains(".Trash") == true)
            await wait(0.5)
            let names = (try? fm.contentsOfDirectory(atPath: model.library.booksFolder.path)) ?? []
            check("\(label): the book is gone, nothing hidden left: \(names)", model.books.isEmpty && names.isEmpty)
            check("\(label): the import is over", importer.jobs.isEmpty && importer.runningProcessID == nil)
            await wait(1)
            check("\(label): and the book didn't come back", model.books.isEmpty && !fm.fileExists(atPath: model.library.packFolder(of: book.id).path))
            if let url, url.lastPathComponent.hasPrefix(book.id) { try? fm.removeItem(at: url) }
            // Keys still coming up after the book is gone, as they would from a real hold.
            press(49)
            send(.keyUp, 46, "m")
            send(.keyUp, 49, " ")
            await wait(0.3)
            check("\(label): the app still answers keys", model.screen == .library)
        }

        enum Setup: String, CaseIterable { case zoom, tap = "tap of m pending", list, search = "list with a search typed", space = "Space held while playing" }
        for replacing in [false, true] {
            for setup in Setup.allCases {
                let label = "\(setup.rawValue)\(replacing ? ", during a Replace" : "")"
                let file = replacing ? big : epub
                guard let book = await freshBook(file) else {
                    check("\(label): a book to start from", false)
                    continue
                }
                model.open(book)
                guard let reader = model.reader else { continue }
                reader.jumpChapter(by: 2, 0)
                model.refresh()
                switch setup {
                case .zoom:
                    send(.keyDown, 46, "m")
                    check("\(label): holding m opens the zoom", await until(2) { model.zoomVisible })
                case .tap:
                    send(.keyDown, 46, "m")
                    check("\(label): the `m` timer is armed", await until(1) { model.mapTimer != nil })
                case .list:
                    press(17, "t")
                    check("\(label): t opens the chapter list", await until(1) { model.chapterListVisible })
                case .search:
                    press(17, "t")
                    _ = await until(1) { model.chapterListVisible }
                    type("chap")
                    await wait(0.3)
                    check("\(label): the list is open with a search", model.chapterListVisible)
                case .space:
                    reader.rampEnabled = false
                    press(49)
                    _ = await until(1) { reader.playing }
                    await wait(0.3)
                    send(.keyDown, 49, " ")
                    await wait(Reader.holdSeconds + 0.15)
                    check("\(label): playing, and slowed by the hold", reader.playing && reader.slowed)
                }
                if replacing {
                    // The same book again, and the delete lands while the compiler works on it.
                    importer.add([file], replacing: true)
                    check("\(label): the replacing import is running", await until(10) { importer.runningProcessID != nil })
                    await wait(0.1)
                }
                let url = await model.delete(book)
                await clean(label, book, url)
                model.trashed.map { if $0.lastPathComponent.hasPrefix("speedreader-selftest-") { try? fm.removeItem(at: $0) } }
            }
        }

        // And the app takes a book afterwards.
        if let book = await freshBook(epub) {
            model.open(book)
            press(49)
            check("a new book plays after all of that", await until(2) { model.reader?.playing == true })
            model.close()
            if let url = await model.delete(book), url.lastPathComponent.hasPrefix(book.id) { try? fm.removeItem(at: url) }
        } else {
            check("a new book imports after all of that", false)
        }
        return ok
    }
}
