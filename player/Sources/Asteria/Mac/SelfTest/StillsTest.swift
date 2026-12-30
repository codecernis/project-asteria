import AppKit
import PlayerCore

extension SelfTest {
    /// Stills of every state of the library screen, for looking at. `--out DIR`; needs the five EPUBs.
    static func stills(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let importer = model.importer
        guard let out = value("--out").map({ URL(filePath: $0) }), let view = app.window.contentView,
            let recorder = try? Recorder(view: view, to: out.appending(path: "unused.mp4")),
            let circle = epub("Circle"), let side = epub("Omniscient Reader's View"), let lord = epub("Lord")
        else { return false }
        func still(_ name: String) async {
            await wait(0.5)
            recorder.still(out.appending(path: "\(name).png"))
            print("  still \(name)")
            fflush(stdout)
        }
        let work = scratch("stills")
        importer.doneSeconds = 600

        // Empty library first, then the five real books arrive by drop.
        await still("empty-library")
        guard let drop = view as? DropView else { return false }
        model.dropping = true
        await still("drop-hover")
        model.dropping = false
        let all = (try? FileManager.default.contentsOfDirectory(atPath: value("--epubs") ?? ""))?.sorted() ?? []
        let files = all.filter { $0.hasSuffix(".epub") }.map { URL(filePath: value("--epubs")!).appending(path: $0) }
        _ = drop.performDragOperation(FakeDrag(files, window: app.window))
        await wait(0.8)
        await still("import-working-first")
        guard await until(120, { model.books.count == 5 }) else { return false }
        _ = await importerSettles(importer)
        await still("import-all-added")
        for job in importer.jobs { importer.dismiss(job.id) }

        // Some reading done, so the progress lines differ.
        for (n, book) in model.books.enumerated() where n < 3 {
            model.open(book)
            model.reader?.jumpChapter(by: 3 + n * 40, 0)
            model.reader?.jump(to: 50)
            model.close()
        }
        model.reload()
        model.selected = 1
        await still("grid-five-books")

        // One generated cover, among the real ones.
        let plain = tinyEpub(title: "A Quiet Harbour Town", in: work)
        importer.add([plain])
        _ = await until(30) { model.books.count == 6 }
        _ = await importerSettles(importer)
        for job in importer.jobs { importer.dismiss(job.id) }
        model.selected = model.books.firstIndex { $0.title == "A Quiet Harbour Town" } ?? 0
        await still("grid-generated-cover")

        // Import rows in every state: a pdf, two that already exist, one that runs and one that waits.
        let pdf = work.appending(path: "notes.pdf")
        try? Data("%PDF-1.4".utf8).write(to: pdf)
        importer.add([pdf, circle, side])
        _ = await until(30) { importer.jobs.filter { $0.state == .asking }.count == 2 }
        importer.add([lord, plain], replacing: true)
        _ = await until(10) { importer.jobs.contains { if case .working(let p) = $0.state { p > 0.3 } else { false } } }
        await still("import-rows-working")
        _ = await until(60) { importer.jobs.contains { $0.state == .done } }
        await still("import-rows-added")
        _ = await importerSettles(importer)
        for job in importer.jobs { importer.dismiss(job.id) }
        _ = await until(2) { importer.jobs.allSatisfy { $0.state == .asking } }
        for job in importer.jobs { importer.cancel(job.id) }

        // The delete sheet.
        let book = model.books[1]
        model.selected = 1
        model.confirmDelete(book)
        _ = await until(2) { app.window.attachedSheet != nil }
        await still("delete-sheet")
        model.sheet?.buttons.last?.performClick(nil)
        _ = await until(2) { app.window.attachedSheet == nil }
        model.confirmReset(book)
        _ = await until(2) { app.window.attachedSheet != nil }
        await still("reset-sheet")
        model.sheet?.buttons.last?.performClick(nil)
        _ = await until(2) { app.window.attachedSheet == nil }

        // The right-click menu, with Open With open.
        popUp(model.menu(for: book), in: view, at: CGPoint(x: 200, y: view.bounds.height - 200), keys: [125, 124]) {
            recorder.still(out.appending(path: "menu-open-with.png"))
        }
        print("  still menu-open-with")
        let moved = model.menu(for: model.books[2])
        // A book whose original has moved, and one that never knew its original, for the tooltips.
        _ = moved

        // Smallest window.
        app.window.setContentSize(NSSize(width: 640, height: 440))
        await still("grid-smallest")
        app.window.setContentSize(NSSize(width: 960, height: 600))

        // The folder trouble screens.
        let missing = work.appending(path: "Not plugged in")
        model.useLibraryFolder(missing)
        await still("folder-missing")
        let shelf = work.appending(path: "read-only")
        try? FileManager.default.createDirectory(at: shelf, withIntermediateDirectories: true)
        for pack in model.library.books().isEmpty ? [] : [] as [BookInfo] { _ = pack }
        model.useLibraryFolder(nil)
        let home = model.library.root.appending(path: "books")
        for book in model.books.prefix(3) {
            try? FileManager.default.createSymbolicLink(at: shelf.appending(path: book.id), withDestinationURL: home.appending(path: book.id))
        }
        chmod(shelf.path, 0o555)
        model.useLibraryFolder(shelf)
        await still("folder-read-only")
        chmod(shelf.path, 0o755)
        let blank = work.appending(path: "blank")
        try? FileManager.default.createDirectory(at: blank, withIntermediateDirectories: true)
        model.useLibraryFolder(blank)
        await still("empty-library-folder")
        model.useLibraryFolder(nil)
        return true
    }

    /// Shows a menu and, from a timer that runs during tracking, presses keys, looks, then closes it.
    static func popUp(_ menu: NSMenu, in view: NSView, at point: CGPoint, keys: [UInt16], look: @escaping () -> Void) {
        nonisolated(unsafe) var step = 0
        nonisolated(unsafe) let (menu, look) = (menu, look)
        let timer = Timer(timeInterval: 0.4, repeats: true) { timer in
            nonisolated(unsafe) let timer = timer
            MainActor.assumeIsolated {
                if step < keys.count {
                    press(keys[step])
                } else if step == keys.count + 1 {
                    look()
                } else if step > keys.count + 1 {
                    timer.invalidate()
                    menu.cancelTracking()
                }
                step += 1
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        menu.popUp(positioning: nil, at: point, in: view)
        timer.invalidate()
    }
}
