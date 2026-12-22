import AppKit
import PlayerCore

extension SelfTest {
    // MARK: Helpers for windows that hold SwiftUI controls

    /// Every accessibility element under a window's content, by walking its tree.
    static func elements(_ root: Any, _ depth: Int = 0) -> [AnyObject] {
        guard depth < 12, let o = root as? AnyObject else { return [] }
        return [o] + (o.accessibilityChildren?() ?? []).flatMap { elements($0, depth + 1) }
    }

    static func buttons(_ window: NSWindow, _ label: String) -> [AnyObject] {
        elements(window.contentView as Any).filter {
            $0.accessibilityRole?() == .button && $0.accessibilityLabel?() == label
        }
    }

    static func texts(_ window: NSWindow) -> [String] {
        elements(window.contentView as Any).filter { $0.accessibilityRole?() == .staticText }.map { "\($0.accessibilityValue?() ?? "")" }
    }

    /// A real mouse down and up at the middle of the nth button with that label.
    @discardableResult
    static func tap(_ label: String, nth: Int = 0, in window: NSWindow) async -> Bool {
        let found = buttons(window, label)
        guard found.indices.contains(nth), let frame = found[nth].accessibilityFrame?() else { return false }
        let point = window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
            NSApp.postEvent(event, atStart: false)
            await wait(0.05)
        }
        await wait(0.1)
        return true
    }

    /// To one of the Settings tabs, by clicking it.
    static func show(_ tab: SettingsTab, in window: NSWindow) async {
        await tap(tab.rawValue, in: window)
        _ = await until(1) { isOn(tab.rawValue, in: window) == true }
        await wait(0.1)
    }

    static func isOn(_ label: String, in window: NSWindow) -> Bool? {
        buttons(window, label).first.map { "\($0.accessibilityValue?() ?? "")" == "on" }
    }

    /// A key typed at a window of its own, through the app's queue.
    static func press(_ code: UInt16, _ chars: String, to window: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                isARepeat: false, keyCode: code)!
            NSApp.postEvent(event, atStart: false)
        }
    }

    /// The window comes forward and is key, so clicks and keys reach it.
    static func bringForward(_ window: NSWindow) async -> Bool {
        // Another app may be taking the focus back, so ask again for a while.
        for _ in 0..<20 {
            NSApp.unhide(nil)
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            if await until(0.5, { NSApp.isActive && window.isKeyWindow }) { return true }
        }
        return false
    }

    // MARK: The test

    /// The Settings window: ⌘, opens one, each control changes, saves and applies at once, and it all survives a relaunch.
    /// `--phase set` does the work and quits; `--phase check` is the relaunch. Needs a home with books.
    static func settings(_ app: AppDelegate) async -> Bool {
        let model = app.model
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        let work = scratch("settings")
        let elsewhere = work.appending(path: "Shelf")
        let watched = work.appending(path: "Drop Here")
        for folder in [elsewhere, watched] { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

        if value("--phase") == "reopen" {
            // ⌘, straight after launch and over and over, at uneven moments, with a book opening and closing in between.
            var opened = 0
            for round in 0..<40 {
                send(.keyDown, 43, ",", .command)
                send(.keyUp, 43, ",", .command)
                if await until(2, { model.settingsWindow?.isVisible == true }) { opened += 1 }
                await wait(Double(round % 5) * 0.03)
                model.settingsWindow?.performClose(nil)
                _ = await until(2) { model.settingsWindow?.isVisible != true }
                if round % 8 == 3 { model.open(model.books[0]) }
                if round % 8 == 7 { model.close() }
            }
            check("⌘, opened and closed Settings \(opened) of 40 times", opened == 40)
            return ok
        }
        if value("--phase") == "stills" {
            // Stills of the window in five states, for looking at. `--out DIR`.
            guard let out = value("--out").map({ URL(filePath: $0) }) else { return false }
            model.openSettings()
            await wait(0.5)  // the window takes its height from the content
            guard let window = model.settingsWindow, let view = window.contentView,
                let recorder = try? Recorder(view: view, to: out.appending(path: "unused.mp4"))
            else { return false }
            window.orderFrontRegardless()
            func still(_ name: String, _ tab: SettingsTab = .library) async {
                model.settingsTab = tab
                await wait(0.6)
                recorder.still(out.appending(path: "settings-\(name).png"))
                print("  still \(name) \(Int(view.frame.width))x\(Int(view.frame.height))")
                fflush(stdout)
            }
            await still("reading", .reading)
            await still("appearance", .appearance)
            await still("default")
            model.useLibraryFolder(URL(filePath: NSHomeDirectory()).appending(path: "Books/Asteria"))
            model.change { $0.defaultWpm = 450; $0.rampUp = false }
            model.useWatchedFolder(watched, enabling: true)
            await still("custom-and-watching")
            model.change { $0.watchFolder = work.appending(path: "Moved Away").path }
            await still("watched-gone")
            model.useLibraryFolder(URL(filePath: "/Volumes/An External Drive With A Long Name/Documents and Settings/Somebody Else/Reading Material/Books Of Every Kind/Asteria Library"))
            model.change { $0.watchFolder = watched.path }
            await still("long-path")
            model.useLibraryFolder(nil)
            model.useWatchedFolder(model.library.defaultFolder)
            await still("refusal")
            return ok
        }

        if value("--phase") == "check" {
            // A new launch: everything the first one set is read back and shown.
            model.openSettings()
            guard let window = model.settingsWindow else { return false }
            await wait(0.3)
            let s = model.settings
            check("default speed came back: \(s.defaultWpm ?? 0)", s.defaultWpm == 375)
            check("the ramp is still off", !s.rampUp && model.library.settings().rampUp == false)
            check("the minimap is still hidden", !model.minimapVisible)
            check("the library folder is still the chosen one", model.library.booksFolder.path == elsewhere.path && model.libraryFolder.path == elsewhere.path)
            check("the watched folder and the switch came back", s.watchFolder == watched.path && s.watching)
            _ = await bringForward(window)
            check("the window says 375 wpm", texts(window).contains("375 wpm"))
            check("the ramp switch shows it", isOn("Start slowly after a pause", in: window) == false)
            await show(.appearance, in: window)
            check("the minimap switch shows it", isOn("Show the minimap", in: window) == false)
            await show(.library, in: window)
            check("the watched folder switch shows it", isOn("Watched folder", in: window) == true)
            check("the library path is shown", texts(window).contains((elsewhere.path as NSString).abbreviatingWithTildeInPath))
            check("Use Default is offered", !buttons(window, "Use Default").isEmpty)
            check("the watcher is running on that folder", model.watcher?.folder.path == watched.path)
            return ok
        }

        guard model.books.count >= 2 else {
            print("needs a home with books")
            return false
        }
        model.ignoresFocus = false

        // ⌘, opens the window, once.
        check("no settings window yet", model.settingsWindow == nil)
        guard await bringForward(app.window) else {
            print("couldn't get the focus")
            return false
        }
        chord(43, ",", .command)
        check("⌘, opens it", await until(2) { model.settingsWindow?.isVisible == true })
        guard let window = model.settingsWindow else { return false }
        check("it is 520 wide and titled Settings", window.contentView?.frame.width == 520 && window.title == "Settings")
        check("it is dark", window.appearance?.name == .darkAqua && window.backgroundColor == Theme.base)
        chord(43, ",", .command)
        await wait(0.2)
        check("a second ⌘, makes no second window", NSApp.windows.filter { $0.title == "Settings" }.count == 1)
        check("it is key", await bringForward(window))
        var say = texts(window)
        let speedShown = say.contains("300 wpm")
        await show(.appearance, in: window)
        say += texts(window)
        await show(.library, in: window)
        say += texts(window)
        for line in ["Default speed", "For books you haven't opened yet.", "Start slowly after a pause", "Pauses at punctuation", "Status windows stay up",
            "Stop at the end of each chapter", "Stop if I nod off", "Typeface", "Text size", "Show guide lines", "Show the minimap",
            "Library folder", "Changing this doesn't move any books.", "Watched folder", "New EPUBs dropped here are imported by themselves."] {
            check("it says: \(line)", say.contains(line))
        }
        check("Use Default is hidden while the default is used", buttons(window, "Use Default").isEmpty)
        check("Choose…, Reveal in Finder are there", buttons(window, "Choose…").count == 2 && buttons(window, "Reveal in Finder").count == 1)
        check("no red lines yet", !say.contains("This folder can't be found.") && !say.contains("That's your library folder. Choose another one."))
        await show(.reading, in: window)

        // Opening it while reading pauses; keys typed there never reach the reader.
        check("the main window is key again", await bringForward(app.window))
        check("a book opens", openBook(model))
        guard let reader = model.reader else { return false }
        reader.jumpChapter(by: 3, 0)
        press(49)
        check("it plays", await until(1) { reader.playing })
        chord(43, ",", .command)
        check("opening settings pauses reading", await until(2) { !reader.playing })
        _ = await bringForward(window)
        let chapter = reader.chapterIndex
        press(4, "h", to: window)
        press(37, "l", to: window)
        press(49, " ", to: window)
        await wait(0.3)
        check("h, l and Space in Settings don't reach the reader", reader.chapterIndex == chapter && !reader.playing)

        // Default speed: shows what a new book would open at, steps by 25 within 100-1000.
        check("it shows the shared speed to begin with", speedShown && model.settings.defaultWpm == nil)
        await tap("Faster", in: window)
        check("Faster is +25, saved at once", model.settings.defaultWpm == 325 && model.library.settings().defaultWpm == 325)
        check("the window shows it", await until(1) { texts(window).contains("325 wpm") })
        model.change { $0.defaultWpm = 1000 }
        await wait(0.2)
        await tap("Faster", in: window)
        check("at 1000 Faster does nothing", model.settings.defaultWpm == 1000)
        model.change { $0.defaultWpm = 100 }
        await wait(0.2)
        await tap("Slower", in: window)
        check("at 100 Slower does nothing", model.settings.defaultWpm == 100)
        model.change { $0.defaultWpm = 350 }
        await wait(0.2)
        await tap("Faster", in: window)
        check("375 for the relaunch", model.settings.defaultWpm == 375 && model.library.settings().defaultWpm == 375)
        model.progress.places = [:]
        model.close()
        let fresh = model.books.first { model.progress.places[$0.id] == nil }
        if let fresh { model.open(fresh) }
        check("a book not opened before opens at it", model.reader?.wpm == 375)
        model.close()

        // The ramp switch applies to the book that is open, at once.
        if let fresh { model.open(fresh) }
        let ramped = model.reader
        await tap("Start slowly after a pause", in: window)
        check("the ramp switch turns it off, saved", model.settings.rampUp == false && model.library.settings().rampUp == false)
        check("it reached the open book", ramped?.rampEnabled == false)
        check("the switch says off", isOn("Start slowly after a pause", in: window) == false)
        model.close()

        // The minimap switch.
        check("the minimap is shown to begin with", model.minimapVisible)
        await show(.appearance, in: window)
        await tap("Show the minimap", in: window)
        check("the minimap switch hides it, saved", !model.minimapVisible && model.library.loadProgress().minimapHidden == true)

        await show(.library, in: window)
        // The library folder: a sheet on this window; changing it closes the open book first and saves its place.
        if let fresh { model.open(fresh) }
        model.reader?.jump(to: 60)
        let bookID = model.reader?.book.id
        let position = model.reader?.position
        model.makePanel = { StubPanel() }
        StubPanel.answer = [elsewhere]
        await tap("Choose…", nth: 0, in: window)
        check("Choose… opens a sheet on the settings window", await until(2) { model.chooser != nil && window.attachedSheet === model.chooser })
        check("and none on the main window", app.window.attachedSheet == nil)
        if let panel = model.chooser { window.endSheet(panel, returnCode: .OK) }
        check("the folder is used", await until(2) { model.library.booksFolder.path == elsewhere.path })
        check("the open book was closed", model.reader == nil && model.screen == .library)
        check("and its place saved", bookID.flatMap { model.library.loadProgress().places[$0]?.position } == position)
        check("it is written to library-folder", (try? String(contentsOf: model.library.root.appending(path: "library-folder"), encoding: .utf8)) == elsewhere.path)
        check("the window shows the path and Use Default", await until(1) { !buttons(window, "Use Default").isEmpty })
        await tap("Use Default", in: window)
        check("Use Default goes back", model.library.booksFolder == model.library.defaultFolder && !FileManager.default.fileExists(atPath: model.library.root.appending(path: "library-folder").path))
        check("and the button goes", await until(1) { buttons(window, "Use Default").isEmpty })
        model.useLibraryFolder(model.library.defaultFolder)
        check("choosing the default folder stores no choice", !FileManager.default.fileExists(atPath: model.library.root.appending(path: "library-folder").path))
        check("Reveal in Finder is there", buttons(window, "Reveal in Finder").count == 1)

        // The watched folder: the switch asks for a folder first; the library folder is refused.
        StubPanel.answer = [model.library.defaultFolder]
        await tap("Watched folder", in: window)
        check("the switch with no folder asks for one, on this window", await until(2) { model.chooser != nil && window.attachedSheet === model.chooser })
        if let panel = model.chooser { window.endSheet(panel, returnCode: .OK) }
        let refusal = "That's your library folder. Choose another one."
        check("the library folder is refused, in words", await until(2) { texts(window).contains(refusal) })
        check("and nothing was switched on", !model.settings.watching && model.settings.watchFolder == nil)
        StubPanel.answer = [model.library.defaultFolder.appending(path: "inside")]
        await tap("Choose…", nth: 1, in: window)
        _ = await until(2) { model.chooser != nil }
        if let panel = model.chooser { window.endSheet(panel, returnCode: .OK) }
        _ = await until(2) { model.chooser == nil }
        check("a folder inside it is refused too", model.settings.watchFolder == nil && model.watchProblem == refusal)
        StubPanel.answer = [watched]
        await tap("Watched folder", in: window)
        _ = await until(2) { model.chooser != nil }
        if let panel = model.chooser { window.endSheet(panel, returnCode: .OK) }
        check("another folder switches it on", await until(2) { model.settings.watching && model.settings.watchFolder == watched.path })
        check("the refusal is gone", await until(1) { !texts(window).contains(refusal) })
        check("it is saved", model.library.settings().watching && model.library.settings().watchFolder == watched.path)
        check("a watcher runs on it", model.watcher?.folder.path == watched.path)
        await tap("Watched folder", in: window)
        check("the switch turns it off, saved, and the watcher stops", !model.settings.watching && model.watcher == nil && !model.library.settings().watching)
        await tap("Watched folder", in: window)
        check("and on again without asking", model.settings.watching && model.chooser == nil && model.watcher != nil)

        // Quit with it all set; the check phase reads it back.
        model.useLibraryFolder(elsewhere)
        await wait(0.3)
        let saved = model.library.settings()
        check("the file on disk matches", saved == model.settings)
        return ok
    }
}
