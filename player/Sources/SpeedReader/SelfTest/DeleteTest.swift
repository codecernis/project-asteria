import AppKit
import PlayerCore

extension SelfTest {
    static var trash: URL { FileManager.default.homeDirectoryForCurrentUser.appending(path: ".Trash") }

    static func trashed(_ prefix: String) -> Set<String> {
        Set(((try? FileManager.default.contentsOfDirectory(atPath: trash.path)) ?? []).filter { $0.hasPrefix(prefix) })
    }

    /// Delete goes to the Trash and keeps the EPUB and the place, and puts back whole. Only packs whose id starts
    /// `speedreader-selftest-` are used, so anything in the Trash is recognisable; each is removed or put back.
    static func deleting(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let importer = model.importer
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        let fm = FileManager.default
        let prefix = "speedreader-selftest-"
        let work = scratch("delete")
        importer.doneSeconds = 0.2
        let epub = tinyEpub(title: "Speedreader Selftest Gone", in: work)
        let before = trashed(prefix)
        importer.add([epub])
        guard await until(30, { model.books.count == 1 }), let book = model.books.first, book.id.hasPrefix(prefix) else {
            print("no book")
            return false
        }
        _ = await until(2) { importer.jobs.isEmpty }
        let pack = model.library.packFolder(of: book.id)

        // A place to keep.
        model.open(book)
        model.reader?.jumpChapter(by: 1, 0)
        model.reader?.jump(to: 20)
        model.close()
        let place = model.progress.places[book.id]
        check("there is a place to keep", place != nil)

        // ⌘⌫ shows the sheet; Cancel changes nothing.
        model.selected = 0
        chord(51, "\u{8}", .command)
        check("⌘⌫ shows a sheet", await until(2) { app.window.attachedSheet != nil && model.sheet != nil })
        if let alert = model.sheet {
            check("it asks the right question", alert.messageText == "Move “\(book.title)” to the Trash?")
            check("it says what is kept", alert.informativeText == "Your EPUB file and your reading place are kept.")
            check("its buttons", alert.buttons.map(\.title) == ["Move to Trash", "Cancel"])
            press(36)  // Return reaches the sheet, not the grid
            await wait(0.3)
            check("Return did not open the book under the sheet", model.screen == .library && app.window.attachedSheet != nil)
            alert.buttons[1].performClick(nil)
        }
        check("Cancel closes the sheet", await until(2) { app.window.attachedSheet == nil })
        check("and keeps the book", fm.fileExists(atPath: pack.path) && model.books.count == 1)

        // ⌘⌫ again, and Move to Trash.
        chord(51, "\u{8}", .command)
        _ = await until(2) { model.sheet != nil }
        model.sheet?.buttons.first?.performClick(nil)
        check("Move to Trash takes the book away", await until(10) { model.books.isEmpty && !fm.fileExists(atPath: pack.path) })
        let added = trashed(prefix).subtracting(before)
        check("one new item in the Trash, named for the pack: \(added)", added.count == 1 && added.first?.hasPrefix(book.id) == true)
        check("the original EPUB is untouched", fm.fileExists(atPath: epub.path))
        check("the reading place is kept", model.progress.places[book.id]?.position == place?.position)

        // Put it back: readable, and it resumes.
        if let name = added.first {
            let back = trash.appending(path: name)
            check("put back", (try? fm.moveItem(at: back, to: pack)) != nil)
            model.reload()
            check("the book is in the library again", model.books.contains { $0.id == book.id })
            if let again = model.books.first(where: { $0.id == book.id }) {
                model.open(again)
                check("it opens and resumes at the kept place", model.reader?.position.hash == place?.position.hash)
                model.close()
            }
        }

        // Delete the open book: back to the library, cleanly.
        model.open(model.books[0])
        let openAt = model.reader?.position
        model.reader?.play(CACurrentMediaTime())
        let url = await model.delete(model.books[0])
        check("deleting the open book returns a Trash URL", url != nil && url?.path.contains(".Trash") == true)
        check("and goes back to the library, closed", model.screen == .library && model.reader == nil && model.books.isEmpty)
        check("the screen may sleep again", !model.keepingAwake)
        check("the place was saved on the way out", model.progress.places[book.id]?.position.chapter == openAt?.chapter)
        if let url { try? fm.removeItem(at: url) }

        // Delete during a Replace of the same book, at every moment of the import.
        let big = tinyEpub(title: "Speedreader Selftest Big", in: work, chapters: 300)
        importer.add([big])
        guard await until(60, { model.books.count == 1 }), let target = model.books.first else { return false }
        _ = await until(2) { importer.jobs.isEmpty }
        var round = 0
        var survived = true
        for pause in [0.0, 0.0, 0.005, 0.01, 0.02, 0.035, 0.05, 0.08] {
            round += 1
            importer.add([big], replacing: true)
            // Start counting from the last stretch of the import, where the folders swap.
            guard await until(10, { importer.jobs.contains { if case .working(let p) = $0.state { p >= (round > 1 ? 0.8 : 0) } else { false } } })
            else { check("round \(round): the import ran", false); break }
            if pause > 0 { await wait(pause) }
            let url = await model.delete(target)
            await wait(0.4)
            let folder = model.library.booksFolder.path
            let names = (try? fm.contentsOfDirectory(atPath: folder)) ?? []
            let clean = !fm.fileExists(atPath: model.library.packFolder(of: target.id).path) && !names.contains { $0.hasPrefix(".") }
            let quiet = importer.jobs.isEmpty && importer.runningProcessID == nil
            if !(clean && quiet && model.books.isEmpty) { survived = false }
            print("    round \(round) pause \(pause)s: trashed \(url?.lastPathComponent ?? "nothing"), clean \(clean), quiet \(quiet)")
            if let url { try? fm.removeItem(at: url) }
            // Put the book back for the next round.
            importer.add([big])
            guard await until(60, { model.books.count == 1 }) else { break }
            _ = await until(2) { importer.jobs.isEmpty }
        }
        check("the book never came back and nothing was left behind, in \(round) rounds", survived)
        for name in trashed(prefix).subtracting(before) { try? fm.removeItem(at: trash.appending(path: name)) }
        check("the Trash is as it was found", trashed(prefix) == before)
        return ok
    }
}
