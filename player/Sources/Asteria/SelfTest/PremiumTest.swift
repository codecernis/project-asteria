import AppKit
import PlayerCore

extension SelfTest {
    /// The settings, the way back, and the animations: every new choice by a real click, then keys pressed in the
    /// middle of each movement. Needs a home with two books or more, `--book` one with chapters and status windows.
    static func premium(_ app: AppDelegate) async -> Bool {
        let model = app.model
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        guard let content = app.window.contentView, model.books.count >= 2 else { return false }

        // MARK: Settings, by clicks
        model.openSettings()
        guard let window = model.settingsWindow, await bringForward(window) else {
            print("couldn't get the focus")
            return false
        }
        await wait(0.3)
        func saved() -> PlayerCore.Settings { model.library.settings() }
        func choose(_ label: String, _ want: String, _ done: () -> Bool) async {
            await tap(label, in: window)
            check(want, await until(1, done) && saved() == model.settings && isOn(label, in: window) == true)
        }
        await choose("Pauses: Long", "long pauses, saved") { model.settings.pauses == .long }
        await choose("Status windows: Until Space", "status windows wait, saved") { model.settings.cards == .wait }
        await choose("Stop at the end of each chapter", "stopping at chapters, saved") { model.settings.stopsAtChapterEnd }
        await choose("Nod off: 10 min", "nodding off after 10 minutes, saved") { model.settings.idleMinutes == 10 }
        await show(.appearance, in: window)
        await choose("Typeface: Rounded", "a rounded typeface, saved") { model.settings.font == .rounded && Theme.face == .rounded }
        await tap("Bigger", in: window)
        check("bigger text, saved", await until(1) { abs(model.settings.textScale - 1.1) < 1e-9 } && saved().textScale == model.settings.textScale)
        await tap("Smaller", in: window)
        await tap("Show guide lines", in: window)
        check("no guide lines", await until(1) { !model.settings.guides && !model.wordView.guides })
        await tap("Show the keys while paused", in: window)
        check("no key hints", await until(1) { !model.settings.keyHints })
        await tap("Only the word while reading", in: window)
        check("only the word", await until(1) { model.settings.wordOnly })
        for name in PlayerCore.Settings.ThemeName.allCases.reversed() {
            await tap("Theme: \(name.rawValue.capitalized)", in: window)
            let there = await until(1) { model.settings.theme == name && Theme.palette == .named(name) }
            check("\(name) goes on both windows at once", there && window.backgroundColor == Theme.base && app.window.backgroundColor == Theme.base
                && app.window.appearance?.name == (name == .paper ? .aqua : .darkAqua))
        }
        check("Mocha is picked, and says so", isOn("Theme: Mocha", in: window) == true && isOn("Theme: Paper", in: window) == false)

        // MARK: They reach the reader
        window.performClose(nil)
        _ = await until(2) { !window.isVisible }
        check("the main window is key again", await bringForward(app.window))
        guard let wanted = value("--book"), let i = model.books.firstIndex(where: { $0.id.hasPrefix(wanted) }) else { return false }
        model.selected = i
        press(36)
        check("Return opens the picked book, cover flying", await until(1) { model.reader != nil } && model.flight.flying)
        check("and the cover doesn't flash up where it's going", model.flight.holdsItsStart)
        guard let reader = model.reader else { return false }
        check("with the pacing from Settings", reader.pacing == Pacing(pauses: .long, cards: .wait) && reader.stopsAtChapterEnd && reader.idleSeconds == 600)
        press(49)
        check("Space at once: it reads, and nothing covers the word", await until(1) { reader.playing } && !model.flight.flying)
        check("the word is in the window", model.wordView.window === app.window && content.subviews.allSatisfy { !($0.layer?.sublayers ?? []).contains { $0.name == "page" } })
        check("nothing but the word shows", model.chromeOpacity == 0 && model.minimapOpacity == 0)
        press(36)
        check("Return pauses", await until(1) { !reader.playing })
        press(36)
        check("Return again reads on", await until(1) { reader.playing })
        press(49)
        _ = await until(1) { !reader.playing }

        // Open, close, open in a fifth of a second.
        press(53)
        press(36)
        press(53)
        press(36)
        check("Esc, Return, Esc, Return: the book is open", await until(2) { model.screen == .reader && model.reader != nil })
        await wait(0.8)
        check("the word is in the window, and nothing over it", model.wordView.window === app.window && !model.flight.flying)
        guard let reader = model.reader else { return false }

        // MARK: Status windows wait
        guard let (chapter, first) = firstCard(model, reader) else {
            check("the book has a status window", false)
            return false
        }
        reader.go(toChapter: chapter)
        while reader.index < first - 2 { reader.skipForTest() }
        press(49)
        check("a status window comes up", await until(8) { reader.token.tag == .card && reader.playing })
        await wait(0.1)
        check("and lets the screen sleep", model.waiting && !model.keepingAwake)
        await wait(reader.token.weight * 60 / Double(reader.wpm) + 1)
        check("it's still there after its time", reader.index == first && reader.playing)
        press(36)
        check("Return pauses on it", await until(1) { !reader.playing } && reader.index == first)
        press(36)
        _ = await until(1) { reader.playing }
        press(49)
        check("Space goes on", await until(1) { reader.index == first + 1 && reader.playing && model.keepingAwake })
        press(49)
        _ = await until(1) { !reader.playing }

        // MARK: The way back
        model.change { $0.cards = .normal }
        let place = (reader.chapterIndex, reader.index)
        press(37, "l")
        press(37, "l")
        check("l twice goes two chapters on", await until(1) { reader.chapterIndex == place.0 + 2 })
        check("and offers the way back", model.canGoBack)
        press(11, "b")
        check("b goes back to the word", await until(1) { reader.chapterIndex == place.0 && reader.index == place.1 } && !reader.playing)
        press(17, "t")
        _ = await until(1) { model.chapterListVisible }
        await wait(0.2)
        press(36)
        check("picking the chapter you're in only closes the list", await until(1) { !model.chapterListVisible } && (reader.chapterIndex, reader.index) == place)
        press(37, "l")
        check("a letter right after that is a key again", await until(1) { reader.chapterIndex == place.0 + 1 })
        press(11, "b")
        _ = await until(1) { reader.chapterIndex == place.0 }

        // With no gap at all: the search box used to keep the keyboard until it was gone from the screen.
        var kept = 0
        for _ in 0..<10 {
            press(17, "t")
            _ = await until(1) { model.chapterListVisible && (app.window.firstResponder as? NSText)?.isFieldEditor == true }
            press(36)
            press(37, "l")
            if await until(0.5, { reader.chapterIndex == place.0 + 1 }) { kept += 1 }
            reader.go(toChapter: place.0)
            await wait(0.1)
        }
        check("a key straight after the list closes is never lost: \(kept) of 10", kept == 10)

        // MARK: Stopping
        reader.jump(to: .max)
        press(49)
        check("it stops at the chapter's end", await until(10) { reader.stop == .chapterEnd } && !reader.playing && model.problem == nil)
        check("on the next one's first word", reader.chapterIndex == place.0 + 1 && reader.index == 0 && model.stop == .chapterEnd)
        check("with the place saved", model.library.loadProgress().places[reader.book.id]?.position == reader.position)
        press(49)
        check("Space reads on", await until(1) { reader.playing && model.stop == nil })
        press(49)
        _ = await until(1) { !reader.playing }

        // MARK: The end, the bottom line, the error
        check("paused, it says where this is in the book: \(model.bookPlace.long)", model.bookPlace.of == reader.book.chapters.count && model.bookPlace.chapter == reader.chapterIndex + 1)
        reader.go(toChapter: reader.book.chapters.count - 1)
        reader.jump(to: .max)
        press(49)
        check("the book ends", await until(12) { model.finished && !model.playing })
        await wait(0.5)
        check("with a last page", texts(app.window).contains("The end") && texts(app.window).contains(reader.book.title))
        model.problem = "Something went wrong."
        await wait(0.5)
        await tap("Something went wrong.", in: app.window)
        check("a click puts an error away", await until(1) { model.problem == nil })

        // ⌘⌫ in the search belongs to the search.
        press(17, "t")
        _ = await until(1) { model.chapterListVisible }
        let item = NSMenuItem(title: "", action: #selector(FileActions.deleteBook), keyEquivalent: "")
        check("⌘⌫ is off while the chapter list is open", model.fileActions?.validateMenuItem(item) == false)
        press(53)
        _ = await until(1) { !model.chapterListVisible }
        check("and on again after", model.fileActions?.validateMenuItem(item) == true)
        press(53)
        check("Esc closes the book", await until(1) { model.screen == .library })
        check("its cover flies back, and isn't there twice", await until(0.3) { model.flight.hidesLanding } && model.flight.holdsItsStart)
        await wait(0.8)
        check("the library is clear", !model.flight.flying && model.grid?.window != nil)

        // The ring goes with the arrow keys, however fast.
        for _ in 0..<6 { press(124) }
        for _ in 0..<6 { press(123) }
        check("arrow keys keep up", await until(1) { model.selected == 0 })
        return ok
    }

    /// Stills of every screen in every theme, for looking at. `--out DIR`, `--small` for the smallest window.
    static func themes(_ app: AppDelegate) async -> Bool {
        let model = app.model
        guard let dir = value("--out").map({ URL(filePath: $0) }), let view = app.window.contentView, let wanted = value("--book"),
            let book = model.books.first(where: { $0.id.hasPrefix(wanted) })
        else { return false }
        if args.contains("--small") { app.window.setContentSize(NSSize(width: 640, height: 440)) }
        if args.contains("--large") { app.window.setContentSize(NSSize(width: 1440, height: 860)) }
        await wait(0.5)
        guard let recorder = try? Recorder(view: view, to: dir.appending(path: "unused.mp4")) else { return false }
        let only = value("--theme").flatMap(PlayerCore.Settings.ThemeName.init)
        for theme in PlayerCore.Settings.ThemeName.allCases where only == nil || only == theme {
            func still(_ name: String) async {
                await wait(0.6)
                recorder.still(dir.appending(path: "\(theme)-\(name).png"))
            }
            model.change { $0.theme = theme }
            model.selected = min(1, model.books.count - 1)
            await still("library")
            model.open(book)
            guard let reader = model.reader else { return false }
            if let (chapter, first) = firstCard(model, reader) {
                reader.go(toChapter: chapter)
                reader.jump(to: first)
                model.refresh()
                await still("card")
                reader.jump(to: 1)
                model.refresh()
                await still("title")
                reader.jump(to: 60)
                model.refresh()
                await still("paused")
                press(49)
                _ = await until(1) { reader.playing }
                await still("reading")
                press(49)
                _ = await until(1) { !reader.playing }
            }
            press(17, "t")
            _ = await until(1) { model.chapterListVisible }
            await still("chapters")
            press(53)
            _ = await until(1) { !model.chapterListVisible }
            model.openZoom()
            await still("zoom")
            model.closeZoom(resume: false)
            reader.go(toChapter: reader.book.chapters.count - 1)
            while !reader.atEnd { reader.skipForTest() }
            model.refresh()
            await still("end")
            model.resetBook(reader.book)
            model.close()
        }
        return true
    }
}
