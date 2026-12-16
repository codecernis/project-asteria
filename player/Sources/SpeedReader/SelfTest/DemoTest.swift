import AppKit
import PlayerCore

/// A drag as a viewer sees it: the files' icons and a pointer, in a small window that follows the pointer.
/// The film only shows this app's windows, and the real drag lives in the window server, so this stands in.
final class DragGhost {
    private final class Art: NSView {
        let icons: [NSImage]
        static let size = NSSize(width: 150, height: 120)
        /// Where the pointer's tip is, from the top left.
        static let tip = NSPoint(x: 8, y: 8)

        init(files: [URL]) {
            icons = files.map { NSWorkspace.shared.icon(forFile: $0.path) }
            super.init(frame: NSRect(origin: .zero, size: Self.size))
        }

        required init?(coder: NSCoder) { nil }

        override func draw(_ rect: NSRect) {
            for (i, icon) in icons.enumerated() {
                icon.draw(in: NSRect(x: 30 + CGFloat(i) * 20, y: 18 + CGFloat(i) * 12, width: 64, height: 64), from: .zero, operation: .sourceOver, fraction: 0.92)
            }
            let badge = NSRect(x: 100, y: 78, width: 22, height: 22)
            Theme.red.setFill()
            NSBezierPath(ovalIn: badge).fill()
            let label = NSAttributedString(
                string: "\(icons.count)", attributes: [.font: NSFont.boldSystemFont(ofSize: 13), .foregroundColor: Theme.base])
            label.draw(at: NSPoint(x: badge.midX - label.size().width / 2, y: badge.midY - label.size().height / 2))
            let pointer = NSCursor.arrow
            pointer.image.draw(at: NSPoint(x: Self.tip.x - pointer.hotSpot.x, y: Self.size.height - Self.tip.y - (pointer.image.size.height - pointer.hotSpot.y)), from: .zero, operation: .sourceOver, fraction: 1)
        }
    }

    let window: NSWindow

    init(files: [URL]) {
        window = NSWindow(contentRect: NSRect(origin: .zero, size: Art.size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.contentView = Art(files: files)
    }

    /// The pointer's tip goes to this point on the screen.
    func move(to point: NSPoint) {
        window.setFrameOrigin(NSPoint(x: point.x - Art.tip.x, y: point.y - (Art.size.height - Art.tip.y)))
        if !window.isVisible { window.orderFrontRegardless() }
    }

    func hide() { window.orderOut(nil) }
}

extension SelfTest {
    /// The pointer goes from one point to the other in `seconds`, easing out; `each` sees every position.
    static func glide(_ ghost: DragGhost, from a: NSPoint, to b: NSPoint, seconds: Double, each: (NSPoint) -> Void) async {
        let steps = max(Int(seconds * 30), 1)
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let e = 1 - (1 - t) * (1 - t)
            let p = NSPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e)
            ghost.move(to: p)
            each(p)
            await wait(1 / 30)
        }
    }

    /// Opens a menu and holds it: a look, then ↓ and → into its first submenu, another look, then closes it.
    /// Menus run their own event loop, so all of it happens from a timer in `.common` mode.
    static func menuTour(
        _ menu: NSMenu, in view: NSView, at point: CGPoint, first: @escaping () -> Void, second: @escaping () -> Void
    ) {
        nonisolated(unsafe) var elapsed = 0.0
        nonisolated(unsafe) var done: Set<Int> = []
        nonisolated(unsafe) let (menu, first, second) = (menu, first, second)
        let timer = Timer(timeInterval: 0.1, repeats: true) { timer in
            nonisolated(unsafe) let timer = timer
            MainActor.assumeIsolated {
                elapsed += 0.1
                func once(_ step: Int, at time: Double, _ work: () -> Void) {
                    if elapsed >= time, !done.contains(step) {
                        done.insert(step)
                        work()
                    }
                }
                once(0, at: 0.5, first)
                once(1, at: 1.3) { press(125) }
                once(2, at: 1.6) { press(124) }
                once(3, at: 2.8, second)
                once(4, at: 3.7) {
                    timer.invalidate()
                    menu.cancelTracking()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        menu.popUp(positioning: nil, at: point, in: view)
        timer.invalidate()
    }

    /// A scripted tour of the app, filmed to `--out` with a numbered still for each state beside it. About 50 seconds:
    /// two EPUBs dragged onto an empty library, a cut to all five books, the arrow keys, the right-click menu,
    /// Settings, then a read: Space held, `m` held, the chapter list, text size, a status window and Esc.
    /// Needs an empty home, `--epubs` with the five EPUBs, and `--book` (a prefix) for the one to read.
    static func demo(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let importer = model.importer
        guard let out = value("--out").map({ URL(filePath: $0) }), let view = app.window.contentView as? DropView,
            let circle = epub("Circle"), let regressor = epub("I'm an Infinite"), let side = epub("Omniscient Reader's View Point"),
            let main = epub("Omniscient Reader's Viewpoint"), let lord = epub("Lord")
        else {
            print("needs --out and --epubs with the five EPUBs")
            return false
        }
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        // The old stills of other runs don't belong beside this film.
        let folder = out.deletingLastPathComponent()
        for old in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where old.hasSuffix(".png") {
            try? FileManager.default.removeItem(at: folder.appending(path: old))
        }
        let front = await bringForward(app.window)
        guard let recorder = try? Recorder(view: view, to: out) else {
            print("couldn't make the film")
            return false
        }
        print("  \(front ? "ok  " : "note") the app is in front")
        var number = 0
        func still(_ name: String) {
            number += 1
            recorder.still(folder.appending(path: String(format: "%02d-%@.png", number, name)))
            print("  still \(number) \(name)")
            fflush(stdout)
        }
        importer.doneSeconds = 1.5
        let window = app.window!
        check("the library starts empty", model.books.isEmpty && model.screen == .library)
        if !model.minimapVisible { model.toggleMinimap() }
        recorder.start()
        await wait(1.2)
        still("empty-library")

        // 1. Two files dragged in. The pointer comes in from the left, the outline shows, the files drop.
        let ghost = DragGhost(files: [circle, regressor])
        let frame = window.frame
        let start = NSPoint(x: frame.minX - 60, y: frame.midY + 160)
        let hover = NSPoint(x: frame.midX - 40, y: frame.midY - 20)
        let drag = FakeDrag([circle, regressor], window: window)
        var entered = false
        await glide(ghost, from: start, to: hover, seconds: 1.0) { p in
            if !entered, p.x > frame.minX + 12 {
                entered = view.draggingEntered(drag) == .copy
            } else if entered {
                _ = view.draggingUpdated(drag)
            }
        }
        check("the drag came into the window and the outline is up", entered && model.dropping)
        await wait(1.0)
        still("drag-over-library")
        check("it is still up after a second", model.dropping)
        ghost.hide()
        check("the drop is taken", view.performDragOperation(drag) && !model.dropping)
        var seen: [Double] = []
        var shown = false
        let both = await until(60) {
            for job in importer.jobs { if case .working(let p) = job.state, seen.last != p { seen.append(p) } }
            if !shown, seen.contains(where: { $0 > 0.2 }) {
                shown = true
                still("importing")
            }
            return model.books.count == 2
        }
        check("both books came in, with progress rising: \(seen)", both && seen.count >= 4 && seen.contains { $0 > 0.2 })
        if !shown { still("importing") }
        _ = await importerSettles(importer)
        check("the rows say Added and go", await until(5) { importer.jobs.isEmpty })
        await wait(0.8)
        check("both have a cover", model.books.allSatisfy { model.library.cover(of: $0.id) != nil })
        still("covers")
        await wait(0.5)

        // The cut: the other three come in the same way, and some reading is done, off camera.
        recorder.cut()
        _ = view.performDragOperation(FakeDrag([side, main, lord], window: window))
        check("the other three came in", await until(240) { model.books.count == 5 })
        _ = await importerSettles(importer)
        _ = await until(5) { importer.jobs.isEmpty }
        let want = value("--book") ?? "omniscient-readers-viewpoint-main"
        guard let target = model.books.first(where: { $0.id.hasPrefix(want) }) else {
            print("no book \(want)")
            return false
        }
        for (n, book) in model.books.filter({ $0.id != target.id }).prefix(3).enumerated() {
            model.open(book)
            model.reader?.jumpChapter(by: 4 + n * 30, 0)
            model.reader?.jump(to: 40 + n * 25)
            model.close()
        }
        model.selected = 0
        _ = await until(2) { model.columns > 0 }
        await wait(0.8)
        recorder.resume()
        await wait(1.2)
        check("the library has five books", model.books.count == 5)
        still("five-books")

        // 2. The arrow keys move the selection.
        func arrow(_ code: UInt16, _ name: String, _ expected: Int) async {
            press(code)
            check("\(name): the selection is on \(expected)", await until(1) { model.selected == expected })
            await wait(0.5)
        }
        let columns = model.columns
        check("the grid has several columns: \(columns)", columns >= 4)
        await arrow(124, "→", 1)
        await arrow(124, "→", 2)
        await arrow(124, "→", 3)
        still("arrow-keys")
        await arrow(123, "←", 2)
        await wait(0.4)

        // 3. The right-click menu on a book, with Open With open, then closed.
        model.selected = 1
        let right = NSEvent.mouseEvent(
            with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        // The cell that answers for this book is the one whose menu selects it.
        var cell: ClickArea.ClickView?
        for candidate in clickViews(view) {
            model.selected = 0
            if candidate.menu(for: right) != nil, model.selected == 1 {
                cell = candidate
                break
            }
        }
        guard let cell else {
            check("a cell answers for the second book", false)
            return false
        }
        guard let menu = cell.menu(for: right) else { return false }
        check("the menu is the book's: \(titles(menu))", titles(menu).first == "Open With" && menu.items[0].isEnabled && menu.items[0].submenu != nil)
        let around = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber))
        nonisolated(unsafe) var opened = 0
        nonisolated(unsafe) var submenu = 0
        nonisolated(unsafe) var highlighted: String?
        let centre = cell.convert(CGPoint(x: cell.bounds.midX, y: cell.bounds.midY), to: view)
        menuTour(menu, in: view, at: centre) {
            opened = NSApp.windows.filter { $0.isVisible && !around.contains($0.windowNumber) }.count
            still("right-click-menu")
        } second: {
            submenu = NSApp.windows.filter { $0.isVisible && !around.contains($0.windowNumber) }.count
            highlighted = menu.highlightedItem?.title
            still("open-with")
        }
        check("the menu was a window of its own (\(opened))", opened >= 1)
        check("and Open With opened a second one (\(submenu))", submenu > opened)
        check("Open With was the highlighted item", highlighted == "Open With")
        check("the menu is gone", NSApp.windows.filter { $0.isVisible && !around.contains($0.windowNumber) }.isEmpty)
        await wait(0.5)

        // 4. Settings, centred over the window, the default speed up and back.
        model.openSettings()
        guard await until(2, { model.settingsWindow?.isVisible == true }), let settings = model.settingsWindow else { return false }
        await wait(0.5)
        let shape = settings.frame
        settings.setFrameOrigin(NSPoint(x: frame.midX - shape.width / 2, y: frame.midY - shape.height / 2))
        check("settings fits in the filmed window (\(Int(shape.width))x\(Int(shape.height)))", frame.contains(settings.frame))
        let keyed = await bringForward(settings)
        print("  \(keyed ? "ok  " : "note") settings is key")
        await wait(0.8)
        still("settings")
        check("it shows 300 wpm", texts(settings).contains("300 wpm"))
        await tap("Faster", in: settings)
        await wait(0.3)
        await tap("Faster", in: settings)
        check("two clicks on Faster: 350", await until(1) { texts(settings).contains("350 wpm") } && model.settings.defaultWpm == 350)
        await wait(0.7)
        still("settings-faster")
        await tap("Slower", in: settings)
        await wait(0.3)
        await tap("Slower", in: settings)
        check("two on Slower: back to 300", await until(1) { texts(settings).contains("300 wpm") } && model.settings.defaultWpm == 300)
        await wait(0.7)
        still("settings-back")
        settings.performClose(nil)
        check("Settings closed", await until(2) { !settings.isVisible })
        check("the book window is key again", await bringForward(window))
        await wait(0.6)

        // 5. A book opened and read.
        model.selected = model.books.firstIndex { $0.id == target.id } ?? 0
        await wait(0.5)
        still("book-picked")
        press(36)
        check("Return opened the book", await until(2) { model.screen == .reader && model.reader?.book.id == target.id })
        guard let reader = model.reader else { return false }
        check("it opens at the speed from Settings", reader.wpm == 300)
        guard let (card, token) = firstCard(model, reader) else { return false }
        await wait(1.0)
        still("book-open")
        press(49)
        check("Space plays", await until(1) { reader.playing })
        await wait(2.0)
        check("and words move", reader.index > 0)
        still("reading")

        // Space held: half speed, and the label says so.
        send(.keyDown, 49, " ")
        check("Space held is half speed", await until(0.5) { reader.slowed && model.slowed && reader.playing })
        await wait(1.5)
        check("the label says so", texts(window).contains { $0.contains("150 wpm, half speed") })
        still("space-held")
        send(.keyUp, 49, " ")
        check("letting go is full speed again, still reading", await until(0.5) { !reader.slowed && !model.slowed && reader.playing })
        await wait(0.6)
        press(49)
        check("a tap pauses", await until(1) { !reader.playing })
        await wait(0.6)

        // m held: the zoom, and a word clicked in it.
        _ = await bringForward(app.window)
        send(.keyDown, 46, "m")
        check("m held opens the zoom", await until(1) { model.zoomVisible })
        let zoom = model.zoomView
        check("it is laid out", await until(1.5) { zoom.layout != nil })
        await wait(1.0)
        still("m-held-zoom")
        let before = reader.index
        var wanted = before
        if let layout = zoom.layout {
            wanted = reader.chapter.tokens.indices.first {
                abs($0 - before) > 8 && reader.chapter.tokens[$0].tag != .pause && layout.rects(ofToken: $0).first.map {
                    $0.minY - zoom.offset > 20 && $0.maxY - zoom.offset < zoom.bounds.height - 20
                } == true
            } ?? before
            if let rect = layout.rects(ofToken: wanted).first { await click(zoom, at: CGPoint(x: rect.minX + 3, y: rect.midY - zoom.offset)) }
        }
        check("a click on a word jumped there", await until(1) { reader.index == wanted } && wanted != before)
        await wait(0.8)
        still("m-held-clicked")
        send(.keyUp, 46, "m")
        check("letting go closes it, and it stays paused", await until(1) { !model.zoomVisible } && !reader.playing && reader.index == wanted)
        await wait(0.6)

        // The chapter list, a number typed, a jump.
        let titles = reader.book.chapters.map(\.title)
        let digits = "12"
        // The field takes the focus only if the window is key when the list opens; another app may be taking it back.
        _ = await bringForward(window)
        await wait(0.4)
        // The click in the zoom left the focus on it.
        window.makeFirstResponder(view)
        press(17, "t")
        check("t opens the chapter list", await until(1) { model.chapterListVisible })
        let focused = await until(1.5) { (window.firstResponder as? NSText)?.isFieldEditor == true }
        // If another app keeps the focus, the query goes in through the model, and the log says so.
        print("  \(focused ? "ok  " : "note") the search field has the focus")
        await wait(0.8)
        still("chapter-list")
        if focused { type(digits) } else { model.searchChapters(digits) }
        let found = ChapterFilter.matches(digits, in: titles)
        check("\"\(digits)\" filters to \(found.count) of \(titles.count) chapters", await until(1) { model.chapterQuery == digits && model.chapterMatches == found } && !found.isEmpty && found.count < titles.count)
        await wait(1.0)
        still("chapter-filtered")
        press(36)
        check("Return jumps to the first match, paused", await until(1) { reader.chapterIndex == found[0] && !model.chapterListVisible && !reader.playing })
        await wait(0.8)
        still("chapter-jumped")

        // Text size: bigger twice, then back.
        let scale = model.settings.textScale
        press(126)
        await wait(0.5)
        press(126)
        check("↑ twice: bigger by two steps", await until(1) { abs(model.settings.textScale - (scale + 2 * Settings.textStep)) < 1e-9 })
        await wait(0.8)
        still("text-bigger")
        press(125)
        await wait(0.5)
        press(125)
        check("↓ twice: back to where it was", await until(1) { abs(model.settings.textScale - scale) < 1e-9 })
        await wait(0.6)
        still("text-back")

        // A status window: read into it, then tap Space to skip it.
        if reader.chapterIndex != card { reader.go(toChapter: card) }
        reader.jump(to: max(token - 20, 0))
        model.refresh()
        check("in the chapter with a status window", reader.chapterIndex == card)
        press(49)
        check("it reads on", await until(1) { reader.playing })
        check("and reaches the status window", await until(30) { reader.token.tag == .card })
        await wait(1.2)
        still("status-window")
        press(49)
        check("a tap on Space skips it", await until(2) { reader.token.tag != .card })
        await wait(0.6)
        press(49)
        check("paused again", await until(1) { !reader.playing })

        // Esc: back to the library.
        press(53)
        check("Esc is back in the library", await until(1.5) { model.screen == .library })
        await wait(1.0)
        still("back-in-library")
        await recorder.stop()
        return ok
    }
}
