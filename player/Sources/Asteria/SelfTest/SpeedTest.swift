import AppKit
import PlayerCore

extension SelfTest {
    /// Speed remembered per book, and the settings that reading uses: text size and the ramp.
    static func speed(_ app: AppDelegate) async -> Bool {
        let model = app.model
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        let library = model.library
        let progressFile = library.root.appending(path: "progress.json")
        let original = try? Data(contentsOf: progressFile)
        defer {
            // Leave the home as found.
            if let original { try? original.write(to: progressFile) } else { try? FileManager.default.removeItem(at: progressFile) }
            try? FileManager.default.removeItem(at: library.root.appending(path: "settings.json"))
        }
        let all = model.books
        guard all.count >= 5 else {
            print("needs five books")
            return false
        }
        let (a, b, c, d, e) = (all[0], all[1], all[2], all[3], all[4])
        func open(_ book: BookInfo) -> Reader? {
            if model.screen == .reader { model.close() }
            model.open(book)
            return model.reader
        }
        func place(_ book: BookInfo, wpm: Int?) {
            guard var p = library.start(ofChapter: 0, of: book) else { return }
            p.wpm = wpm
            model.progress.places[book.id] = p
        }
        model.progress.places = [:]
        model.progress.wpm = 300
        model.change { $0.defaultWpm = nil }

        // Opening: the place's own speed, else the old shared one for a book with a place, else the default, else the shared one.
        place(a, wpm: 450)
        place(b, wpm: nil)
        check("a place with its own speed opens at it", open(a)?.wpm == 450)
        check("a place without one opens at the shared speed", open(b)?.wpm == 300)
        check("no place and no default: the shared speed", open(c)?.wpm == 300)
        model.change { $0.defaultWpm = 425 }
        check("no place: the default speed", open(d)?.wpm == 425)
        check("a place without its own speed ignores the default", open(b)?.wpm == 300)
        check("and a place with one ignores it too", open(a)?.wpm == 450)

        // Saving: ← and → change this book only.
        guard let reader = open(d) else { return false }
        check("d, now with a place, is still at 425", reader.wpm == 425)
        press(124)
        press(124)
        press(123)
        check("→ → ← is +25", await until(1) { reader.wpm == 450 })
        press(53)
        _ = await until(1) { model.screen == .library }
        let disk = library.loadProgress()
        check("the speed is saved with the book", disk.places[d.id]?.wpm == 450)
        check("the shared speed is never written again", disk.wpm == 300)
        check("other books keep theirs: what each was opened at", disk.places[a.id]?.wpm == 450 && disk.places[b.id]?.wpm == 300)
        model.change { $0.defaultWpm = 200 }
        check("reopened, it is its own again", open(d)?.wpm == 450)
        press(124)
        check("the other books don't follow", await until(1) { model.reader?.wpm == 475 } && model.progress.places[a.id]?.wpm == 450)
        press(53)
        _ = await until(1) { model.screen == .library }
        check("a book without a place gets the new default", open(e)?.wpm == 200)
        model.change { $0.defaultWpm = nil }

        // Text size.
        guard let r = open(a) else { return false }
        r.jump(to: 40)
        let view = model.wordView
        let scaleOnDisk = { library.settings().textScale }
        check("it starts at 1.0", model.settings.textScale == 1 && view.textScale == 1)
        let size = view.fontSize
        send(.keyDown, 24, "=", .command)
        check("⌘= is bigger text", await until(1) { model.settings.textScale == 1.1 })
        check("it reaches the word view and the font grows", view.textScale == 1.1 && view.fontSize > size)
        check("and it's saved", scaleOnDisk() == 1.1)
        send(.keyDown, 24, "+", [.command, .shift])
        check("⌘+ is bigger text", await until(1) { model.settings.textScale == 1.2 })
        send(.keyDown, 27, "-", .command)
        check("⌘− is smaller text", await until(1) { model.settings.textScale == 1.1 })
        press(126)
        check("↑ is bigger text", await until(1) { model.settings.textScale == 1.2 })
        press(125)
        press(125)
        check("↓ is smaller text", await until(1) { model.settings.textScale == 1.0 })
        check("neither changes the speed", r.wpm == 450)
        for _ in 0..<8 { press(125) }
        check("the smallest is 0.6", await until(1) { model.settings.textScale == 0.6 })
        press(125)
        await wait(0.1)
        check("and it stops there", model.settings.textScale == 0.6 && scaleOnDisk() == 0.6)
        for _ in 0..<12 { press(126) }
        check("the largest is 1.6", await until(1) { model.settings.textScale == 1.6 })
        press(126)
        await wait(0.1)
        check("and it stops there", model.settings.textScale == 1.6 && scaleOnDisk() == 1.6)
        check("a new launch reads it back", AppModel(library: library).wordView.textScale == 1.6)
        check("the menu has Bigger Text and Smaller Text", NSApp.mainMenu?.items.contains { $0.submenu?.items.map(\.title).contains("Bigger Text") == true } == true)
        check("the paragraph below follows the size", model.wordSize(in: view.bounds.size) == view.fontSize)

        // The ramp switch applies to the open book and the next.
        model.change { $0.rampUp = false }
        press(49)
        _ = await until(1) { r.playing }
        check("ramp off: full speed from the first word", r.ramp(at: CACurrentMediaTime()) == 1)
        press(49)
        _ = await until(1) { !r.playing }
        model.change { $0.rampUp = true }
        press(49)
        _ = await until(1) { r.playing }
        check("ramp on again", r.ramp(at: CACurrentMediaTime()) > 1.4)
        press(49)
        _ = await until(1) { !r.playing }
        model.change { $0.rampUp = false }
        press(53)
        _ = await until(1) { model.screen == .library }
        check("a book opened later follows the switch", open(b)?.ramp(at: CACurrentMediaTime()) == 1)
        model.change { $0.rampUp = true; $0.textScale = 1 }
        return ok
    }
}
