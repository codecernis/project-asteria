import AppKit
import PlayerCore

extension SelfTest {
    // MARK: Helpers shared by the library tests

    /// The folder of EPUB copies a run was given with `--epubs`.
    static func epub(_ prefix: String) -> URL? {
        guard let dir = value("--epubs"),
            let name = (try? FileManager.default.contentsOfDirectory(atPath: dir))?.sorted().first(where: { $0.hasPrefix(prefix) })
        else { return nil }
        return URL(filePath: dir).appending(path: name)
    }

    /// A small EPUB built with macOS's zip, like the compiler's own tests. `chapters` of about 200 words each.
    /// `prologue` puts a chapter before the others, and `paragraphs` makes them longer or shorter: a later edition of the same book.
    static func tinyEpub(title: String, in dir: URL, chapters: Int = 2, paragraphs count: Int = 6, prologue: Bool = false) -> URL {
        let fm = FileManager.default
        let src = dir.appending(path: "src-\(title.hashValue.magnitude)")
        try? fm.removeItem(at: src)
        try? fm.createDirectory(at: src.appending(path: "META-INF"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: src.appending(path: "OPS"), withIntermediateDirectories: true)
        func write(_ text: String, _ path: String) { try? Data(text.utf8).write(to: src.appending(path: path)) }
        write(#"<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>"#, "META-INF/container.xml")
        var items = "", refs = ""
        for i in (prologue ? -1 : 0)..<chapters {
            let paragraphs = (0..<count).map { p in
                "<p>" + (0..<5).map { s in
                    "Chapter \(i) paragraph \(p) sentence \(s) of \(title) walks slowly through the quiet harbour town."
                }.joined(separator: " ") + "</p>"
            }.joined()
            write("<html><head><title>x</title></head><body><h1>\(i < 0 ? "Prologue" : "Chapter \(i + 1)")</h1>\(paragraphs)</body></html>", "OPS/ch\(i).xhtml")
            items += #"<item id="c\#(i)" href="ch\#(i).xhtml"/>"#
            refs += #"<itemref idref="c\#(i)"/>"#
        }
        write(
            "<package><metadata><dc:title>\(title)</dc:title><dc:creator>Test Author</dc:creator></metadata><manifest>\(items)</manifest><spine>\(refs)</spine></package>",
            "OPS/book.opf")
        let file = dir.appending(path: "\(title).epub")
        try? fm.removeItem(at: file)
        let zip = Process()
        zip.executableURL = URL(filePath: "/usr/bin/zip")
        zip.currentDirectoryURL = src
        zip.arguments = ["-qr", file.path, "."]
        try? zip.run()
        zip.waitUntilExit()
        return file
    }

    static func scratch(_ name: String) -> URL {
        let dir = (value("--scratch").map { URL(filePath: $0) } ?? FileManager.default.temporaryDirectory).appending(path: name)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A key with modifiers, through the app's queue, so the real menu key equivalents run.
    static func chord(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: NSApp.windows.first?.windowNumber ?? 0, context: nil, characters: chars,
            charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        NSApp.postEvent(event, atStart: false)
    }

    /// A view or accessibility element somewhere under `root`.
    static func find(_ root: Any, depth: Int = 0, where match: (NSObject) -> Bool) -> NSObject? {
        guard depth < 40, let element = root as? NSObject else { return nil }
        let object = element as AnyObject
        if match(element) { return element }
        for child in object.accessibilityChildren?() ?? [] {
            if let found = find(child, depth: depth + 1, where: match) { return found }
        }
        return nil
    }

    /// Presses a button the way a click would: a real mouse down and up at its middle.
    static func clickButton(_ label: String, in app: AppDelegate) async -> Bool {
        guard let view = app.window.contentView,
            let button = find(view, where: { ($0 as AnyObject).accessibilityRole?() == .button && ($0 as AnyObject).accessibilityLabel?() == label }),
            let frame = (button as AnyObject).accessibilityFrame?()
        else { return false }
        let onScreen = NSRect(x: frame.midX, y: frame.midY, width: 0, height: 0)
        let point = app.window.convertPoint(fromScreen: onScreen.origin)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
            NSApp.postEvent(event, atStart: false)
            await wait(0.05)
        }
        return true
    }

    /// A drag that carries only these files, on a pasteboard of its own.
    final class FakeDrag: NSObject, NSDraggingInfo {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("speedreader-selftest-\(UUID())"))
        let window: NSWindow?

        init(_ files: [URL], window: NSWindow?) {
            self.window = window
            super.init()
            pasteboard.clearContents()
            pasteboard.writeObjects(files as [NSURL])
        }

        var draggingDestinationWindow: NSWindow? { window }
        var draggingSourceOperationMask: NSDragOperation { .copy }
        var draggingLocation: NSPoint { NSPoint(x: 100, y: 100) }
        var draggedImageLocation: NSPoint { draggingLocation }
        var draggedImage: NSImage? { nil }
        var draggingPasteboard: NSPasteboard { pasteboard }
        var draggingSource: Any? { nil }
        var draggingSequenceNumber: Int { 1 }
        var draggingFormation: NSDraggingFormation {
            get { .default }
            set {}
        }
        var animatesToDestination: Bool {
            get { false }
            set {}
        }
        var numberOfValidItemsForDrop: Int {
            get { pasteboard.pasteboardItems?.count ?? 0 }
            set {}
        }
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        func enumerateDraggingItems(
            options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?, classes classArray: [AnyClass],
            searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
        ) {}
        func resetSpringLoading() {}
    }

    /// A panel that answers for a person: whatever it is asked, it was given these files.
    final class StubPanel: NSOpenPanel {
        nonisolated(unsafe) static var answer: [URL] = []
        override var urls: [URL] { Self.answer }
    }

    static func importerSettles(_ importer: Importer, _ limit: Double = 60) async -> Bool {
        await until(limit) { !importer.jobs.contains { $0.state == .waiting || { if case .working = $0.state { true } else { false } }($0) } }
    }

    // MARK: The test

    /// Import by the button, ⌘O and a drop; progress; a mixed drop; Replace keeps the place, also in a book that's open and playing.
    static func importing(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let importer = model.importer
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        guard let side = epub("Omniscient Reader's View Point"), let circle = epub("Circle"), let window = app.window else {
            print("needs --epubs with the real EPUBs")
            return false
        }
        let work = scratch("import")
        let tiny = tinyEpub(title: "Speedreader Selftest Tiny", in: work)
        importer.doneSeconds = 0.5
        check("the library starts empty", model.books.isEmpty)

        // The Import button: a real click, then a sheet that is set up right.
        model.makePanel = { StubPanel() }
        StubPanel.answer = [tiny]
        check("the button is there", await clickButton("Import", in: app))
        check("the click opened the panel", await until(2) { model.chooser != nil })
        if let panel = model.chooser {
            check("it takes EPUBs only", panel.allowedContentTypes == [.epub])
            check("it takes several at once", panel.allowsMultipleSelection && !panel.canChooseDirectories)
            check("it is a sheet", window.attachedSheet === panel)
            window.endSheet(panel, returnCode: .OK)
        }
        check("the book from the button is in the library", await until(20) { model.books.count == 1 })
        _ = await importerSettles(importer)

        // ⌘O reaches the same place.
        StubPanel.answer = [side]
        chord(31, "o", .command)
        check("⌘O opened the panel", await until(2) { model.chooser != nil })
        if let panel = model.chooser { window.endSheet(panel, returnCode: .OK) }
        var seen: [Double] = []
        let imported = await until(30) {
            for job in importer.jobs { if case .working(let p) = job.state, seen.last != p { seen.append(p) } }
            return model.books.count == 2
        }
        check("the book from ⌘O is in the library", imported)
        check("progress rose while it worked: \(seen)", seen.count >= 2 && seen == seen.sorted() && (seen.last ?? 0) > 0)
        _ = await importerSettles(importer)
        check("its row says Added and goes away", importer.jobs.first?.state == .done)
        check("the row is gone after the delay", await until(3) { importer.jobs.isEmpty })

        // A drop: enter shows the outline, leave hides it, and it only takes files on the library screen.
        guard let drop = window.contentView as? DropView else { return false }
        let one = FakeDrag([circle], window: window)
        check("a drag over the library is welcome", drop.draggingEntered(one) == .copy && model.dropping)
        drop.draggingExited(one)
        check("leaving takes the outline away", !model.dropping)
        check("a drag with no files is refused", drop.draggingEntered(FakeDrag([], window: window)) == [])
        check("the drop is taken", drop.performDragOperation(one) && !model.dropping)
        check("the book from the drop is in the library", await until(30) { model.books.count == 3 })
        _ = await importerSettles(importer)
        _ = await until(3) { importer.jobs.isEmpty }

        // A mix: two good files, a pdf, a folder and one of them again.
        let pdf = work.appending(path: "notes.pdf")
        try? Data("%PDF-1.4".utf8).write(to: pdf)
        let folder = work.appending(path: "A Folder.epub")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let second = tinyEpub(title: "Speedreader Selftest Second", in: work)
        let third = tinyEpub(title: "Speedreader Selftest Third", in: work)
        _ = drop.performDragOperation(FakeDrag([second, third, pdf, folder, second], window: window))
        check("five rows at once", importer.jobs.count == 5)
        check("the pdf and the folder say so at once", importer.jobs.filter { $0.state == .failed("This isn't an EPUB.") }.count == 2)
        check("only one import runs at a time", await until(1) { importer.runningProcessID != nil })
        check("the repeat waits, then asks", await until(30) { importer.jobs.contains { $0.state == .asking } })
        _ = await importerSettles(importer)
        check("the two good files were added", model.books.count == 5)
        check("exactly one row asks, with Replace and Cancel", importer.jobs.filter { $0.state == .asking }.count == 1)
        if let job = importer.jobs.first(where: { $0.state == .asking }) { importer.cancel(job.id) }
        check("Cancel clears the question", !importer.jobs.contains { $0.state == .asking })
        for job in importer.jobs where job.state != .done { importer.dismiss(job.id) }
        check("the close buttons clear the failed rows", importer.jobs.allSatisfy { $0.state == .done })
        _ = await until(3) { importer.jobs.isEmpty }

        // Two repeats ask together; Replace All answers both.
        importer.add([tiny, second])
        check("two repeats both ask", await until(30) { importer.jobs.filter { $0.state == .asking }.count == 2 })
        importer.replaceAll()
        print("    after replaceAll: \(importer.jobs.map(\.state))")
        let settled = await importerSettles(importer)
        print("    settled: \(importer.jobs.map(\.state))")
        check("Replace All imports both", settled && importer.jobs.allSatisfy { $0.state == .done })
        _ = await until(3) { importer.jobs.isEmpty }

        // Replace keeps the place, by the paragraph.
        guard let book = model.books.first(where: { $0.id.hasPrefix("circle") }) else { return false }
        model.open(book)
        guard let reader = model.reader else { return false }
        reader.jumpChapter(by: 2, 0)
        reader.jump(to: min(reader.chapter.tokens.count - 1, 120))
        let before = reader.position
        let word = reader.token.text
        model.close()
        importer.add([circle])
        check("a repeat of a real book asks", await until(30) { importer.jobs.contains { $0.state == .asking } })
        if let job = importer.jobs.first { importer.replace(job.id) }
        let replaced = await until(30) { importer.jobs.first?.state == .done }
        print("    after replace: \(importer.jobs.map(\.state)) \(replaced)")
        check("Replace imports it again", replaced)
        if let again = model.books.first(where: { $0.id == book.id }) {
            model.open(again)
            check(
                "it resumes in the same paragraph, at the same word",
                model.reader?.position.hash == before.hash && model.reader?.chapterIndex == before.chapter && model.reader?.token.text == word)
            model.close()
        } else {
            check("the book is still there", false)
        }
        _ = await until(3) { importer.jobs.isEmpty }

        // Replace while it is open and playing: the same place, still playing.
        guard let live = model.books.first(where: { $0.id == book.id }) else { return false }
        model.open(live)
        guard let old = model.reader else { return false }
        old.jumpChapter(by: 1, 0)
        old.jump(to: 40)
        model.refresh()
        old.rampEnabled = false
        old.play(CACurrentMediaTime())
        model.refresh()
        var atDone: (chapter: Int, hash: String)?
        let real = importer.onDone
        importer.onDone = { id in
            atDone = (old.chapterIndex, old.position.hash)
            real?(id)
        }
        importer.add([circle], replacing: true)
        check("it imports without asking", await until(30) { importer.jobs.first?.state == .done })
        importer.onDone = real
        let new = model.reader
        check("the reader was swapped for a new one", new != nil && new !== old)
        check("it is on the same chapter and paragraph", new?.chapterIndex == atDone?.chapter && new?.position.hash == atDone?.hash)
        check("it is still playing", new?.playing == true && model.screen == .reader)
        let index = new?.index ?? 0
        await wait(1.5)
        check("and moving", (model.reader?.index ?? 0) > index)
        model.close()
        _ = await until(3) { importer.jobs.isEmpty }

        // A child that dies without a last line.
        importer.add([side], replacing: true)
        _ = await until(10) { importer.runningProcessID != nil }
        if let pid = importer.runningProcessID { kill(pid, SIGKILL) }
        check(
            "a killed import says it stopped",
            await until(5) { importer.jobs.first?.state == .failed("The import stopped unexpectedly.") })
        for job in importer.jobs { importer.dismiss(job.id) }
        _ = await until(5) { importer.runningProcessID == nil }
        await importer.tidy()
        let left = ((try? FileManager.default.contentsOfDirectory(atPath: model.library.booksFolder.path)) ?? []).filter { $0.hasPrefix(".") }
        check("tidy leaves no half-built folders \(left)", left.isEmpty)
        check("the book is still whole after the kill", model.library.books().contains { $0.id == book.id })
        return ok
    }
}
