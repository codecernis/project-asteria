import AppKit
import PlayerCore

extension SelfTest {
    /// The grid's click layer.
    static func clickView(in view: NSView) -> ClickArea.ClickView? {
        (view as? ClickArea.ClickView) ?? view.subviews.lazy.compactMap { clickView(in: $0) }.first
    }

    /// The middle of a book's cell, in window coordinates.
    static func cellPoint(_ i: Int, in clicks: ClickArea.ClickView) -> CGPoint {
        let (column, row) = (CGFloat(i % clicks.columns), CGFloat(i / clicks.columns))
        return clicks.convert(
            CGPoint(
                x: column * (CoverGrid.cell + CoverGrid.gap) + CoverGrid.cell / 2,
                y: row * (CoverGrid.cellHeight + CoverGrid.gap) + CoverGrid.cellHeight / 2), to: nil)
    }

    static func titles(_ menu: NSMenu) -> [String] { menu.items.filter { !$0.isSeparatorItem }.map(\.title) }

    /// The right-click menu, the grid's keys and the File menu; both resets. Needs the five real books in the library.
    static func bookMenu(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let importer = model.importer
        let fm = FileManager.default
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        guard model.books.count == 5, let view = app.window.contentView else {
            print("needs the five real books")
            return false
        }
        importer.doneSeconds = 0.2
        let book = model.books[0]

        // The menu's items, in order, and what Open With holds.
        let menu = model.menu(for: book)
        check(
            "the items: \(titles(menu))",
            titles(menu) == ["Open With", "Reset Chapter Progress", "Reset Book Progress…", "Re-import", "Delete…"])
        let apps = menu.items[0].submenu?.items ?? []
        check("Open With lists apps with icons: \(apps.dropLast().map(\.title))", apps.count >= 3 && apps.dropLast(2).allSatisfy { $0.image != nil })
        check("the first app is the default one", apps.first?.title.hasSuffix("(default)") == true)
        check("Reveal in Finder comes last, after a separator", apps.last?.title == "Reveal in Finder" && apps.dropLast().last?.isSeparatorItem == true)
        check("an unread book has both resets off, with the reason", ["Reset Chapter Progress", "Reset Book Progress…"].allSatisfy { t in
            let item = menu.items.first { $0.title == t }
            return item?.isEnabled == false && item?.toolTip == "You haven't started this book."
        })
        check("Open With, Re-import and Delete are on", [0, 3, 4].allSatisfy { i in menu.items.filter { !$0.isSeparatorItem }[i].isEnabled })

        // The two ways a book loses its original: it moves, or it never said where it was.
        let work = scratch("bookmenu")
        let tiny = tinyEpub(title: "Speedreader Selftest Menu", in: work)
        importer.add([tiny])
        guard await until(30, { model.books.count == 6 }), let small = model.books.first(where: { $0.title.hasSuffix("Menu") }) else { return false }
        _ = await until(2) { importer.jobs.isEmpty }
        let moved = work.appending(path: "Moved.epub")
        try? fm.moveItem(at: tiny, to: moved)
        let gone = model.menu(for: small)
        check("a moved original: Open With is off, with the reason", gone.items[0].isEnabled == false && gone.items[0].toolTip == "The original EPUB has moved.")
        check("and Re-import asks for the file instead", titles(gone).contains("Re-import…"))
        try? fm.moveItem(at: moved, to: tiny)

        // Re-import from the original keeps the place and never asks.
        model.open(small)
        model.reader?.jumpChapter(by: 1, 0)
        model.reader?.jump(to: 30)
        let word = model.reader?.token.text
        model.close()
        let again = model.menu(for: small)
        again.performActionForItem(at: again.items.firstIndex { $0.title == "Re-import" }!)
        check("Re-import replaces without asking", await until(30) { importer.jobs.first?.state == .done })
        _ = await until(2) { importer.jobs.isEmpty }
        if let fresh = model.books.first(where: { $0.id == small.id }) {
            model.open(fresh)
            check("and the place is kept", model.reader?.token.text == word && model.reader?.chapterIndex == 1)
            model.close()
        }
        let pack = model.library.packFolder(of: small.id).appending(path: "book.json")
        if let text = try? String(contentsOf: pack, encoding: .utf8),
            let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        {
            var plain = json
            plain["source_path"] = nil
            try? JSONSerialization.data(withJSONObject: plain).write(to: pack)
        }
        model.reload()
        if let unknown = model.books.first(where: { $0.id == small.id }) {
            let none = model.menu(for: unknown)
            check("no known original: the reason is different", none.items[0].isEnabled == false && none.items[0].toolTip == "Import this book again to link its EPUB.")
            model.makePanel = { StubPanel() }
            StubPanel.answer = []
            none.performActionForItem(at: none.items.firstIndex { $0.title == "Re-import…" }!)
            check("Re-import… asks for the file", await until(2) { model.chooser != nil })
            if let panel = model.chooser { app.window.endSheet(panel, returnCode: .cancel) }
            check("and Cancel closes it", await until(2) { model.chooser == nil })
        }

        // Both resets, with the speed and the time last read kept.
        let id = book.id
        model.open(book)
        model.reader?.jumpChapter(by: 3, 0)
        model.reader?.jump(to: 50)
        model.close()
        let stamp = Date(timeIntervalSince1970: 1_700_000_000)
        model.progress.places[id]?.wpm = 410
        model.progress.places[id]?.updated = stamp
        model.write()
        check("the book now has progress", model.fraction(of: book) > 0)
        let started = model.menu(for: book)
        check("so both resets are on", started.items.filter { !$0.isSeparatorItem }[1...2].allSatisfy(\.isEnabled))
        started.performActionForItem(at: started.items.firstIndex { $0.title == "Reset Chapter Progress" }!)
        let place = model.progress.places[id]
        check("Reset Chapter Progress goes to the chapter's first word", place?.position.chapter == 3 && place?.position.word == 0)
        check("and its place in the book follows", abs((place?.fraction ?? 0) - book.fraction(chapter: 3, within: 0)) < 1e-9)
        check("the speed and the time are kept", place?.wpm == 410 && place?.updated == stamp)
        model.open(book)
        check("the reader opens at that word", model.reader?.chapterIndex == 3 && model.reader?.index == 0)
        model.close()
        // close() writes a fresh place; put back what the reset is meant to keep.
        model.progress.places[id]?.updated = stamp
        model.progress.places[id]?.wpm = 410
        model.write()

        started.performActionForItem(at: started.items.firstIndex { $0.title == "Reset Book Progress…" }!)
        check("Reset Book Progress… asks first, as a sheet", await until(2) { app.window.attachedSheet != nil && model.sheet != nil })
        check("the question", model.sheet?.messageText == "Go back to the start of “\(book.title)”?")
        check("its buttons", model.sheet?.buttons.map(\.title) == ["Reset", "Cancel"])
        model.sheet?.buttons[1].performClick(nil)
        _ = await until(2) { app.window.attachedSheet == nil }
        check("Cancel leaves the place alone", model.progress.places[id]?.position.chapter == 3)
        started.performActionForItem(at: started.items.firstIndex { $0.title == "Reset Book Progress…" }!)
        _ = await until(2) { model.sheet != nil }
        model.sheet?.buttons[0].performClick(nil)
        check("Reset puts it at the very start", await until(2) { model.progress.places[id]?.position.chapter == 0 })
        let reset = model.progress.places[id]
        check("word 0, fraction 0", reset?.position.word == 0 && reset?.fraction == 0)
        check("the grid says New", progressLabel(model.fraction(of: book)) == "New")
        check("the speed and the time are kept", reset?.wpm == 410 && reset?.updated == stamp)
        check("and the resets are off again", model.menu(for: book).items[2].isEnabled == false)

        // The grid by keys. 640 wide is three to a row.
        app.window.setContentSize(NSSize(width: 640, height: 440))
        check("three columns at the smallest width", await until(2) { model.columns == 3 })
        model.selected = 0
        func key(_ code: UInt16) async -> Int {
            press(code)
            await wait(0.15)
            return model.selected
        }
        check("→ moves one cell", await key(124) == 1)
        check("↓ moves one row", await key(125) == 4)
        check("↓ at the last row stays", await key(125) == 4)
        check("↑ moves one row back", await key(126) == 1)
        check("← moves one cell back", await key(123) == 0)
        check("↑ at the first row stays", await key(126) == 0)
        model.selected = 2
        check("↓ from a full row to a short one lands on the last cell", await key(125) == model.books.count - 1)
        model.selected = 3
        press(36)
        check("Return opens the selected book", await until(2) { model.reader?.book.id == model.books[3].id })
        press(53)
        check("Esc comes back", await until(2) { model.screen == .library })
        model.selected = 1
        press(49)
        check("Space opens it too", await until(2) { model.reader?.book.id == model.books[1].id })

        // The File menu: ⌘O only in the library, ⌘⌫ for the open book too.
        guard let file = NSApp.mainMenu?.item(withTitle: "File")?.submenu else { return false }
        file.update()
        let (importItem, deleteItem) = (file.items.first { $0.title == "Import…" }!, file.items.first { $0.title == "Delete Book…" }!)
        check("Import… is ⌘O and Delete Book… is ⌘⌫", importItem.keyEquivalent == "o" && deleteItem.keyEquivalent == "\u{8}" && importItem.keyEquivalentModifierMask == .command)
        check("while reading, Import… is off and Delete Book… is on", !importItem.isEnabled && deleteItem.isEnabled)
        chord(31, "o", .command)
        await wait(0.4)
        check("⌘O while reading does nothing", model.chooser == nil)
        press(53)
        _ = await until(2) { model.screen == .library }
        file.update()
        check("back in the library, Import… is on", importItem.isEnabled)

        // The real right-click and left-click, on the cells themselves.
        app.window.setContentSize(NSSize(width: 960, height: 600))
        await wait(0.6)
        if let clicks = clickView(in: view) {
            func right(_ point: CGPoint) -> NSMenu? {
                clicks.menu(for: NSEvent.mouseEvent(
                    with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            }
            let hits = model.books.indices.filter { i in
                right(cellPoint(i, in: clicks)).map(titles) == titles(model.menu(for: model.books[i])) && model.selected == i
            }
            check("right-click gives each book its own menu: \(hits.count) of \(model.books.count)", hits.count == model.books.count)
            let gap = clicks.convert(CGPoint(x: CoverGrid.cell + CoverGrid.gap / 2, y: 100), to: nil)
            check("and none between books", right(gap) == nil)
            // The last right-click can select a book below the fold, which scrolls the grid: aim after it has settled.
            model.selected = 0
            await wait(0.6)
            let wanted = min(2, model.books.count - 1)
            let point = cellPoint(wanted, in: clicks)
            let book = model.books[wanted]
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                NSApp.postEvent(
                    NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!,
                    atStart: false)
            }
            check("a click opens that book", await until(2) { model.reader?.book.id == book.id })
            press(53)
            _ = await until(2) { model.screen == .library }
        } else {
            check("the grid has a click layer", false)
        }

        // A delete confirm reaches the sheet, and an Import click is refused in a read-only folder.
        model.access = .readOnly
        check("a read-only folder turns Re-import and Delete off", model.menu(for: book).items.filter { !$0.isSeparatorItem }[3...4].allSatisfy { !$0.isEnabled })
        model.reload()
        return ok
    }
}
