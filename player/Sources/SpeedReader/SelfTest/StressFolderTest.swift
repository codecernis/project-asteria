import AppKit
import PlayerCore

extension SelfTest {
    /// Every string an element offers a screen reader: its label, title and value.
    static func spoken(_ o: NSObject) -> [String] {
        let element = o as AnyObject
        var out: [String] = []
        if let label = element.accessibilityLabel?() { out.append(label) }
        if let title = element.accessibilityTitle?() { out.append(title) }
        if o.responds(to: Selector(("accessibilityValue"))), let value = o.value(forKey: "accessibilityValue") as? String { out.append(value) }
        return out
    }

    /// Whether this exact text is somewhere in the window, as a person using VoiceOver would find it.
    static func isOnScreen(_ text: String, in view: NSView?) -> Bool {
        guard let view else { return false }
        return find(view) { spoken($0).contains(text) } != nil
    }

    /// A folder chooser that answers for a person.
    final class StubFolder: NSOpenPanel {
        nonisolated(unsafe) static var answer: URL?
        override var url: URL? { Self.answer }
        override var urls: [URL] { Self.answer.map { [$0] } ?? [] }
    }

    /// The library folder removed, renamed or made read-only (`--mode`), at four moments (`--phase`):
    /// `seed` reads a little and leaves a place, to be run before the folder is touched;
    /// `launch` starts with the folder already gone, so it needs `--spare`, a good folder to point at (for `renamed`,
    /// the renamed folder itself); `running` does it on the library screen; `reading` does it under an open book.
    static func stressfolder(_ app: AppDelegate) async -> Bool {
        let model = app.model
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        let fm = FileManager.default
        let phase = value("--phase") ?? "launch"
        let mode = value("--mode") ?? "removed"
        let folder = model.library.booksFolder
        let seedFile = model.library.root.appending(path: "stress-place.txt")

        if phase == "seed" {
            guard openBook(model), let reader = model.reader else { return false }
            reader.jumpChapter(by: 2 - reader.chapterIndex, 0)
            reader.jump(to: 70)
            let place = reader.position
            model.close()
            try? "\(place.chapter) \(place.hash)".write(to: seedFile, atomically: true, encoding: .utf8)
            print("seeded: chapter \(place.chapter) paragraph hash \(place.hash)")
            return model.library.loadProgress().places[reader.book.id] != nil
        }

        /// The place the seed left, or the one this run makes.
        var wanted: (chapter: Int, hash: String, id: String)?
        if phase == "launch" {
            let text = (try? String(contentsOf: seedFile, encoding: .utf8))?.split(separator: " ").map(String.init) ?? []
            let id = model.progress.places.keys.sorted().first
            if text.count == 2, let chapter = Int(text[0]), let id { wanted = (chapter, text[1], id) }
            check("a place was left to keep: \(wanted.map { "\($0.id) chapter \($0.chapter)" } ?? "none")", wanted != nil)
        }
        let spare = value("--spare").map { URL(filePath: $0) }
        let out = value("--out").map { URL(filePath: $0) }
        let recorder = app.window.contentView.flatMap { try? Recorder(view: $0, to: (out ?? fm.temporaryDirectory).appending(path: "unused.mp4")) }
        func still(_ name: String) {
            if let out { recorder?.still(out.appending(path: "folder-\(phase)-\(mode)-\(name).png")) }
        }

        var moved = folder
        func damage() {
            switch mode {
            case "removed": try? fm.removeItem(at: folder)
            case "renamed":
                moved = folder.deletingLastPathComponent().appending(path: "books-renamed")
                try? fm.moveItem(at: folder, to: moved)
            default: try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
            }
        }
        /// What the library screen has to say, from the app's own accessibility tree.
        func onScreen(_ text: String) -> Bool { isOnScreen(text, in: app.window.contentView) }
        func hasButton(_ label: String) -> Bool {
            guard let view = app.window.contentView else { return false }
            return find(view) { o in
                (o as AnyObject).accessibilityRole?() == .button && (o as AnyObject).accessibilityLabel?() == label
            } != nil
        }
        let notice = mode == "readonly" ? "This folder is read-only. You can read, but not import or delete." : "Can't find your library folder."
        /// The library screen after the folder went wrong: the message, the button, and no way to import.
        func libraryShowsTrouble(_ label: String) async {
            let wantAccess: Library.Access = mode == "readonly" ? .readOnly : .missing
            check("\(label): the app knows the folder is \(wantAccess)", await until(3) { model.access == wantAccess })
            await wait(0.4)
            check("\(label): on the library screen", model.screen == .library && model.reader == nil)
            check("\(label): the message is on screen: \(notice)", onScreen(notice))
            check("\(label): the Choose folder… button is on screen", hasButton("Choose folder…"))
            if mode == "readonly" {
                check("\(label): the books can still be seen: \(model.books.count)", !model.books.isEmpty)
            } else {
                check("\(label): no books are listed", model.books.isEmpty)
                check("\(label): the folder path is shown", onScreen(model.library.booksFolder.path))
            }
            check("\(label): ⌘O and Import do nothing", { model.chooseBooks(); return model.chooser == nil }())
            still(label.replacingOccurrences(of: " ", with: "-"))
        }
        /// Choose a good folder through the button, as a person would.
        func recover(_ label: String) async {
            let good = phase != "launch" && mode == "renamed" ? moved : spare
            guard let good else {
                check("\(label): a good folder to choose", false)
                return
            }
            StubFolder.answer = good
            model.makePanel = { StubFolder() }
            check("\(label): the click on Choose folder… worked", await clickButton("Choose folder…", in: app))
            check("\(label): it opened the chooser", await until(2) { model.chooser != nil })
            if let panel = model.chooser { app.window.endSheet(panel, returnCode: .OK) }
            check("\(label): the library is ready again", await until(3) { model.access == .ready })
            check("\(label): it points at the folder: \(model.library.booksFolder.path)", model.library.booksFolder.path == good.path)
            check("\(label): its books are back: \(model.books.count)", !model.books.isEmpty)
            await wait(0.4)
            check("\(label): the message and button are gone", !onScreen(notice) && !hasButton("Choose folder…"))
            let remembered = (try? String(contentsOf: model.library.root.appending(path: "library-folder"), encoding: .utf8)) ?? ""
            check("\(label): the choice is saved for next time", remembered.trimmingCharacters(in: .whitespacesAndNewlines) == good.path)
            still("recovered")
        }

        switch phase {
        case "launch":
            await libraryShowsTrouble("before launch")
            check("the saved places are all still there", model.progress.places.count >= 1)
            await recover("before launch")
            if let wanted {
                check("the reading place is in the file", model.library.loadProgress().places[wanted.id]?.position.hash == wanted.hash)
                if let book = model.books.first(where: { $0.id == wanted.id }) {
                    model.open(book)
                    check(
                        "the book resumes at the place left (chapter \(wanted.chapter))",
                        model.reader?.chapterIndex == wanted.chapter && model.reader?.position.hash == wanted.hash)
                    model.close()
                } else {
                    check("the book is in the chosen folder", false)
                }
            }
        case "running":
            guard let book = model.books.first else { return false }
            model.open(book)
            model.reader?.jumpChapter(by: 2, 0)
            model.reader?.jump(to: 60)
            let place = model.reader?.position
            model.close()
            check("a place to keep", model.progress.places[book.id] != nil && place != nil)
            await wait(0.3)
            damage()
            // What the app does when it comes to the front.
            app.applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
            await libraryShowsTrouble("while running")
            check("the place is still saved", model.library.loadProgress().places[book.id]?.position.hash == place?.hash)
            await recover("while running")
            if let again = model.books.first(where: { $0.id == book.id }) {
                model.open(again)
                check("the book resumes at the same place", model.reader?.position.hash == place?.hash && model.reader?.chapterIndex == place?.chapter)
                model.close()
            } else {
                check("the book is in the chosen folder", false)
            }
        case "reading":
            guard let book = model.books.first else { return false }
            model.open(book)
            guard let reader = model.reader else { return false }
            reader.jumpChapter(by: 2 - reader.chapterIndex, 0)
            reader.jump(to: 60)
            model.refresh()
            reader.changeSpeed(by: 600 - reader.wpm, CACurrentMediaTime())
            press(49)
            check("reading", await until(2) { reader.playing })
            await wait(1)
            damage()
            // Ahead: the chapter after this one was likely loaded already; the ones after that can't be.
            let at = reader.chapterIndex
            for _ in 0..<4 {
                press(37, "l")
                await wait(0.15)
            }
            print("    pressed l four times from chapter \(at): now chapter \(reader.chapterIndex)")
            // Let it run to the end of the chapter it is in, which needs the next one.
            reader.jump(to: reader.chapter.tokens.count - 12)
            if !reader.playing { press(49) }
            await wait(3)
            print("    after running to the end of the chapter: chapter \(reader.chapterIndex), playing \(reader.playing), message \"\(model.problem ?? "none")\"")
            let stuck = mode != "readonly" && reader.chapterIndex < at + 4
            if mode == "readonly" {
                check("reading carries on through chapters in a read-only folder", reader.chapterIndex >= at + 4 || reader.playing)
            } else {
                check("the app is alive and on the reader screen", model.screen == .reader)
                check("it didn't get past what was loaded ahead (chapter \(reader.chapterIndex))", stuck)
                check("a clear message says why it stopped: \"\(model.problem ?? "none")\"", model.problem != nil)
                check("and it is on the screen", model.problem.map { isOnScreen($0, in: app.window.contentView) } ?? false)
            }
            still("reading")
            let here = reader.position
            press(53)  // Esc: back to the library, saving the place
            check("Esc goes back to the library", await until(2) { model.screen == .library })
            check("the place is saved", model.library.loadProgress().places[book.id]?.position.hash == here.hash)
            app.applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
            await libraryShowsTrouble("after reading")
            await recover("after reading")
            if let again = model.books.first(where: { $0.id == book.id }) {
                model.open(again)
                check("the book resumes where reading stopped", model.reader?.position.hash == here.hash && model.reader?.chapterIndex == here.chapter)
                model.close()
            } else {
                check("the book is in the chosen folder", false)
            }
        default:
            print("unknown phase \(phase)")
            return false
        }
        // So the folder can be cleaned up.
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        return ok
    }
}
