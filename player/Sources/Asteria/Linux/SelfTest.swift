import CGtk
import Foundation
import PlayerCore

/// `asteria --selftest NAME`: the app tries itself, in its own window, and says what it found. Needs ASTERIA_HOME.
enum SelfTest {
    static let name: String? = arguments.first == "--selftest" ? arguments.dropFirst().first : nil
    static var requested: Bool { name != nil }
    private static var failed = 0

    static func check(_ what: String, _ ok: Bool, _ detail: String = "") {
        if !ok { failed += 1 }
        say("\(ok ? "ok  " : "FAIL") \(what)\(detail.isEmpty ? "" : "  (\(detail))")")
    }

    static func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }

    /// Asks every frame's length until it's so, or the time is up.
    static func until(_ seconds: Double, _ so: () -> Bool) async -> Bool {
        let end = Desktop.now() + seconds
        while !so() {
            if Desktop.now() > end { return false }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return true
    }

    static func run(_ model: AppModel) {
        guard let name else { return }
        // From a thread of its own: neither timers that never come back nor a loop that never ends can outlast it.
        let limit = Double(ProcessInfo.processInfo.environment["ASTERIA_TEST_SECONDS"] ?? "") ?? 60
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: limit)
            FileHandle.standardOutput.write(Data("FAIL \(name) didn't finish\n".utf8))
            exit(1)
        }
        model.ignoresFocus = true
        Task {
            switch name {
            case "loop": await loop(model)
            case "tour": await tour(model)
            case "keys": await keys(model)
            case "hold": await hold(model)
            case "mouse": await mouse(model)
            case "dialogs": await dialogs(model)
            case "settings": await settings(model)
            case "card": await card(model)
            case "steady": await steady(model)
            case "read-on": await readOn(model)
            case "title": await longTitle(model)
            case "layout": await layout(model)
            case "where": whereAmI(model)
            default: check("a test called \(name)", false)
            }
            say(failed == 0 ? "\(name): passed" : "\(name): \(failed) FAILED")
            exit(failed == 0 ? 0 : 1)
        }
    }

    // MARK: Hands and eyes

    /// Another program, waited for.
    @discardableResult
    static func shell(_ command: String...) async -> String {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = command
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let handle = pipe.fileHandleForReading
        return await Task.detached {
            let out = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return out
        }.value
    }

    /// Real presses, through the screen's own keyboard.
    static func press(_ keys: String...) async {
        for key in keys { await shell("xdotool", "key", key) }
        await rest(0.12)
    }
    static func rest(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// A picture of the whole screen, to be looked at.
    static func shot(_ name: String) async {
        await rest(0.25)
        await shell("import", "-window", "root", "/shots/\(name).png")
    }

    /// The keyboard goes to the book window: there's no window manager here to hand it over.
    static func focus(_ model: AppModel) async {
        // Wayland's desktop hands the keyboard over itself, and xdotool can't see its windows.
        if !onWayland {
            let id = await shell("xdotool", "search", "--name", "^Asteria$").split(separator: "\n").last.map(String.init) ?? ""
            await shell("xdotool", "windowfocus", "--sync", id)
        }
        _ = await until(2) { model.screens.window?.isActive == true }
    }

    static var onWayland: Bool { ProcessInfo.processInfo.environment["GDK_BACKEND"] == "wayland" }

    static var books: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: URL(filePath: "/books"), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "epub" }.sorted { $0.path < $1.path }
    }

    // MARK: Every screen, to look at

    private static func tour(_ model: AppModel) async {
        let tag = ProcessInfo.processInfo.environment["ASTERIA_TEST_ARGS"].flatMap { $0.isEmpty ? nil : $0 } ?? "mocha"
        if let theme = PlayerCore.Settings.ThemeName(rawValue: tag) { model.change { $0.theme = theme } }
        func shot(_ name: String) async { await Self.shot("\(tag)-\(scale)x-\(name)") }
        await focus(model)
        check("the window has the keyboard", model.screens.window?.isActive == true)
        if model.books.count < books.count {
            await shot("empty")
            model.importer.add(books + [URL(filePath: "/tmp/notes.pdf")])
            _ = await until(20) { if case .working(let p)? = model.importer.jobs.first(where: { $0.state != .waiting && !$0.needsYou })?.state { p > 0.3 } else { false } }
            await shot("importing")
        }
        check("every book is in the library", await until(60) { model.books.count == books.count && model.importer.jobs.allSatisfy(\.needsYou) }, "\(model.books.count)")
        await rest(1)
        for job in model.importer.jobs { job.state == .asking ? model.importer.cancel(job.id) : model.importer.dismiss(job.id) }
        await press("Right")
        await shot("library")
        await press("Return")
        check("Return opens a book", model.screen == .reader)
        await rest(0.3)
        await shot("opened")
        // Well into the book, where there are words, messages and status windows.
        if let reader = model.reader { reader.go(toChapter: min(12, reader.book.chapters.count - 1)); for _ in 0..<60 { reader.step(by: 1) } ; model.refresh() }
        await shot("paused")
        await press("space")
        await rest(1.5)
        check("space reads", model.playing)
        await shot("reading")
        await press("Return")
        check("Return pauses", !model.playing)
        await press("t")
        await shot("chapters")
        await shell("xdotool", "type", "the")
        await shot("chapter-search")
        await press("Escape")
        await shell("xdotool", "keydown", "m")
        await rest(0.8)
        await shot("map-held")
        await shell("xdotool", "keyup", "m")
        await rest(0.2)
        if let reader = model.reader, let chapter = cards(in: reader.book, model) {
            reader.go(toChapter: chapter)
            while reader.token.tag != .card, reader.index + 1 < reader.chapter.tokens.count { reader.step(by: 1) }
            model.refresh()
            await shot("card")
        }
        if let reader = model.reader {
            reader.go(toChapter: reader.book.chapters.count - 1)
            reader.jump(to: reader.chapter.tokens.count - 4)
            model.refresh()
            await press("space")
            check("the book ends", await until(8) { model.finished && !model.playing })
            await shot("end")
        }
        await press("Escape")
        check("Esc goes back to the library", model.screen == .library)
        for tab in SettingsTab.allCases {
            model.settingsTab = tab
            model.openSettings()
            await rest(0.3)
            await shot("settings-\(tab.rawValue.lowercased())")
        }
        gtk_window_close(model.screens.settings!.widget.to(GtkWindow.self))
        await rest(0.2)
        await focus(model)
        await shell("xdotool", "mousemove", "\(100 * scale)", "\(220 * scale)")
        await rest(0.2)
        await shell("xdotool", "click", "3")
        await rest(0.3)
        check("a right click shows the menu", model.screens.window?.menuIsUp == true)
        await shot("menu")
    }

    /// A status window, in the theme ASTERIA_TEST_ARGS names.
    private static func card(_ model: AppModel) async {
        await focus(model)
        _ = await one(model)
        let tag = ProcessInfo.processInfo.environment["ASTERIA_TEST_ARGS"] ?? "mocha"
        if let theme = PlayerCore.Settings.ThemeName(rawValue: tag) { model.change { $0.theme = theme } }
        model.openFromGrid(0)
        guard let reader = model.reader else { return check("the book opens", false) }
        if let at = reader.chapter.tokens.firstIndex(where: { $0.tag == .card }) { reader.jump(to: at) }
        check("a status window is found", reader.token.tag == .card)
        model.refresh()
        await shot("\(tag)-\(scale)x-card")
        await press("Escape")
        await shell("xdotool", "mousemove", "\(100 * scale)", "\(220 * scale)")
        await shot("\(tag)-\(scale)x-hover")
    }

    // MARK: Every key in the README

    private static func keys(_ model: AppModel) async {
        await focus(model)
        let book = await one(model)
        await press("Return")
        guard let reader = model.reader else {
            await shot("not-open")
            return check("the book opens", false, "active \(model.screens.window?.isActive == true)")
        }
        check("the book opens", reader.book.id == book)
        func at() -> [Int] { [reader.chapterIndex, reader.index] }
        for _ in 0..<40 { reader.step(by: 1) }

        await press("space")
        check("Space reads", await until(1) { model.playing })
        await press("Return")
        check("Return pauses", !model.playing)
        await press("Return")
        check("Return reads", model.playing)
        await press("space")
        check("Space pauses", await until(1) { !model.playing })
        await press("shift+K")
        await press("shift+J")
        check("capitals work too", !model.playing)
        var was = at()
        await press("k")
        check("k goes a word on", at()[1] > was[1])
        await press("j")
        check("j goes a word back", at() == was)
        for _ in 0..<3 { await press("bracketright") }
        check("] goes a sentence on", at()[1] > was[1])
        was = at()
        await press("bracketleft")
        check("[ goes back", at()[1] < was[1] || at()[0] < was[0])
        let speed = model.wpm
        await press("Right")
        check("Right is faster", model.wpm == speed + 25 && model.speedChanged)
        await press("Left")
        check("Left is slower", model.wpm == speed)
        let size = model.settings.textScale
        await press("Up")
        check("Up is bigger", model.settings.textScale > size)
        await press("Down", "Down")
        check("Down is smaller", model.settings.textScale < size)
        await press("ctrl+equal")
        check("Ctrl+= is bigger", abs(model.settings.textScale - size) < 0.001)
        await press("ctrl+minus")
        check("Ctrl+- is smaller", model.settings.textScale < size)
        await press("ctrl+plus")

        await press("l")
        check("l goes to the next chapter", at() == [1, 0])
        await press("h")
        check("h goes to the one before", at()[0] == 0)
        await press("b")
        check("b goes back to where you were", model.canGoBack || at() != [0, 0], "\(at())")

        // m: a tap is the minimap, a hold is the page.
        let map = model.minimapVisible
        await press("m")
        check("m hides or shows the minimap", model.minimapVisible != map)
        await press("m")
        await shell("xdotool", "keydown", "m")
        check("m held shows the page", await until(1.5) { model.zoomVisible })
        await rest(0.6)
        check("m still held keeps it", model.zoomVisible)
        await shell("xdotool", "keyup", "m")
        check("m let go hides it", await until(1) { !model.zoomVisible })
        check("a hold leaves the minimap alone", model.minimapVisible == map)

        // Space: a hold is half speed.
        await press("Return")
        await rest(0.3)
        await shell("xdotool", "keydown", "space")
        check("Space held is half speed", await until(1.5) { model.slowed || model.holding })
        await rest(0.6)
        check("a held Space repeats and stays held", model.playing && (model.slowed || model.holding))
        await shell("xdotool", "keyup", "space")
        check("let go, it's full speed again", await until(1) { !model.slowed && !model.holding } && model.playing)
        await press("Return")

        await press("t")
        check("t opens the chapters", model.chapterListVisible)
        await shell("xdotool", "type", "chapter")
        await rest(0.2)
        check("letters search", model.chapterQuery == "chapter", model.chapterQuery)
        await press("ctrl+BackSpace")
        check("Ctrl+Backspace clears the search, not the book", model.chapterQuery.isEmpty && !model.sheetIsUp && model.reader != nil, model.chapterQuery)
        await press("Down", "Return")
        check("Return picks a chapter", !model.chapterListVisible)
        await press("t", "Escape")
        check("Esc closes the chapters, not the book", !model.chapterListVisible && model.reader != nil)
        await press("k")
        check("keys go back to the reader", model.chapterQuery.isEmpty && !model.playing)

        // A status window: Space skips it.
        if let card = reader.chapter.tokens.firstIndex(where: { $0.tag == .card }) {
            reader.jump(to: card)
            model.refresh()
            await press("Return")
            check("a status window is up", model.playing && reader.index == card)
            await press("space")
            check("Space skips it", await until(1) { reader.index > card } && model.playing, "\(reader.index)")
            await press("Return")
        }

        // Another window in front.
        model.ignoresFocus = false
        await press("space")
        check("reading", model.playing)
        await press("ctrl+comma")
        check("Ctrl+, opens Settings", await until(2) { model.screens.settings != nil })
        await frontWindow("Asteria Settings")
        check("losing the keyboard pauses", await until(2) { !model.playing })
        let place = model.progress.places[reader.book.id]?.position
        check("and saves the place", place == reader.position)
        await press("Escape")
        await focus(model)
        await rest(0.2)
        check("coming back stays paused", !model.playing)
        model.ignoresFocus = true

        await press("Escape")
        check("Esc goes to the library", model.screen == .library)
        await press("Return")
        check("and Return opens it at the same place", model.reader?.position == place)
        await press("Escape")
        model.importer.add([URL(filePath: "/made/film/The Salt Clock.epub")])
        _ = await until(15) { model.books.count == 2 }
        let chosen = model.selected
        await press(chosen == 0 ? "Right" : "Left")
        check("arrows move between books", model.selected != chosen)
        await press(chosen == 0 ? "Left" : "Right")
        check("and back", model.selected == chosen)
        while model.books.indices.contains(model.selected), model.books[model.selected].id != book { await press("Right") }
        model.screens.answer = { _ in false }
        await press("Delete")
        check("Delete asks, and Cancel keeps the book", model.books.count == 2)
        model.screens.answer = { _ in true }
        await press("ctrl+BackSpace")
        check("Ctrl+Backspace deletes to the Trash", await until(5) { model.books.count == 1 })
        let trash = URL(filePath: NSHomeDirectory()).appending(path: ".local/share/Trash/files")
        check("where it can be found", ((try? FileManager.default.contentsOfDirectory(atPath: trash.path)) ?? []).contains(book), trash.path)
    }

    /// One small book in the library, which is empty before.
    static func one(_ model: AppModel) async -> String {
        model.importer.add([URL(filePath: "/linux/test/little.epub")])
        _ = await until(20) { model.books.count == 1 && model.importer.jobs.allSatisfy { $0.state == .done } }
        _ = await until(6) { model.importer.jobs.isEmpty }
        check("the little book is in", model.books.count == 1, "\(model.importer.jobs.map(\.state))")
        return model.books.first?.id ?? ""
    }

    // MARK: The word stays put, and on time

    /// The anchor letter's middle, measured on the drawn pixels: a thousand different words from a real book if there is one.
    /// A very long word is drawn between every few, as one that shrinks once put the next word off.
    private static func hold(_ model: AppModel) async {
        if let book = books.first {
            model.importer.add([book])
            _ = await until(50) { !model.books.isEmpty }
        } else {
            _ = await one(model)
        }
        model.openFromGrid(0)
        guard let reader = model.reader else { return check("the book opens", false) }
        var words: [Token] = []
        var known: Set<String> = []
        for chapter in reader.book.chapters.indices where words.count < 1000 {
            reader.go(toChapter: chapter)
            for token in reader.chapter.tokens where token.tag != .card && !token.text.isEmpty && words.count < 1000 {
                if known.insert(token.text).inserted, !Words(token.text, Ink(0), Theme.reading(92)).isMissingLetters { words.append(token) }
            }
        }
        let long = Token(text: "Extraordinarilyunreasonablylongwordthatnobodywouldeversay", anchor: 4)
        let view = WordView()
        for face in PlayerCore.Settings.ReadingFont.allCases {
            Theme.face = face
            var off: [(String, Double)] = []
            for (i, token) in words.enumerated() {
                if i % 10 == 0 {
                    view.token = long
                    _ = view.measuredAnchor(1200, 800)
                }
                view.token = token
                if let by = view.measuredAnchor(1200, 800) { off.append((token.text, by)) }
            }
            let (least, most) = (off.min { $0.1 < $1.1 }!, off.max { $0.1 < $1.1 }!)
            check("\(face.rawValue): the anchor stays within 0.1 px over \(off.count) words", most.1 - least.1 < 0.1, "\(least) to \(most)")
        }
    }

    /// Reads at 400 wpm and compares every word with when it was due. ASTERIA_TEST_ARGS is for how many seconds.
    private static func steady(_ model: AppModel) async {
        let seconds = Double(ProcessInfo.processInfo.environment["ASTERIA_TEST_ARGS"] ?? "") ?? 40
        await focus(model)
        if model.books.isEmpty { model.importer.add(books) }
        _ = await until(60) { model.books.count >= max(books.count, 1) && !model.importer.jobs.contains { $0.unfinished } }
        model.openFromGrid(0)
        guard let reader = model.reader else { return check("the book opens", false) }
        reader.changeSpeed(by: 400 - reader.wpm, Desktop.now())
        reader.idleSeconds = nil
        await press("space")
        await rest(Reader.rampSeconds + 0.5)
        // The formula has no slow start in it, and one follows every status window.
        reader.rampEnabled = false
        var (shown, weights): ([Double], [Double]) = ([], [])
        model.onAdvance = { at in
            shown.append(at)
            weights.append(reader.token.weight)
        }
        // Whether the work was done by the time the frame was due, and how far apart the frames came.
        var (missed, frames, gaps, last) = (0, 0, 0, 0.0)
        var length = 0.0
        let frame = model.wordView.onFrame
        model.wordView.onFrame = { at, long in
            frame?(at, long)
            frames += 1
            length = long
            if Desktop.now() > at { missed += 1 }
            if last > 0, at - last > long * 1.5 { gaps += 1 }
            last = at
        }
        await rest(seconds)
        model.onAdvance = nil
        model.wordView.onFrame = frame
        check("it read all along", reader.playing && Double(shown.count) > seconds * 400 / 60 / 3, "\(shown.count) words")
        guard shown.count > 20 else { return }
        var due = shown[0]
        var late: [Double] = [0]
        for i in 1..<shown.count {
            due += weights[i - 1] * 60 / 400
            late.append(shown[i] - due)
        }
        func ms(_ s: Double) -> String { "\((s * 10_000).rounded() / 10) ms" }
        func middle(_ part: [Double]) -> Double { part.sorted()[part.count / 2] }
        let fifth = max(late.count / 5, 1)
        let (first, end) = (middle(Array(late.prefix(fifth))), middle(Array(late.suffix(fifth))))
        check("lateness doesn't build up", abs(end - first) <= max(length, 0.0167), "first fifth \(ms(first)), last fifth \(ms(end))")
        let base = middle(late)
        let near = late.filter { abs($0 - base) <= 0.0167 }.count
        check("95 words in 100 come within a frame of their moment", near * 100 >= late.count * 95, "\(near) of \(late.count), worst \(ms(late.map { abs($0 - base) }.max()!))")
        say("     \(frames) frames, \(gaps) with one missing before them, work not done in time for \(missed)")
    }

    // MARK: For linux/safety, which starts and kills the app

    /// Opens the first book and reads until it's stopped, saying where it is as it goes.
    private static func readOn(_ model: AppModel) async {
        _ = await until(20) { !model.books.isEmpty }
        model.openFromGrid(0)
        await focus(model)
        guard let reader = model.reader else { return say("no book") }
        await press("space")
        model.onAdvance = { at in say("at \(reader.chapterIndex) \(reader.index) \(at)") }
        await rest(1000)
    }

    private static func longTitle(_ model: AppModel) async {
        _ = await until(10) { model.books.contains { $0.title.count > 100_000 } }
        await rest(1)
        var worst = 0.0
        for _ in 0..<5 {
            model.selected = (model.selected + 1) % max(model.books.count, 1)
            let from = Desktop.now()
            await rest(0.05)
            worst = max(worst, Desktop.now() - from - 0.05)
        }
        check("a title as long as a novel doesn't hold up the library", worst < 0.2, "\(Int(worst * 1000)) ms")
    }

    /// A Russian keyboard with an English one beside it. Keys by number: 45 is k, 32 is o.
    private static func layout(_ model: AppModel) async {
        await focus(model)
        _ = await one(model)
        await shell("setxkbmap", "-layout", "ru,us")
        await press("Return")
        guard let reader = model.reader else { return check("the book opens", false) }
        await press("45")
        check("k steps a word on a Russian keyboard", reader.index == 1, "\(reader.index)")
        await press("Escape")
        await press("ctrl+32")
        check("and Ctrl+O imports", await until(2) { model.screens.choosing })
    }

    /// Opens the first book and says where that is.
    private static func whereAmI(_ model: AppModel) {
        say("books \(model.books.count)")
        model.openFromGrid(0)
        if let reader = model.reader { say("at \(reader.chapterIndex) \(reader.index) \(reader.token.text)") }
        if let problem = model.problem { say("problem \(problem)") }
    }

    static var scale: Int { Int(ProcessInfo.processInfo.environment["SCALE"] ?? "") ?? 1 }

    /// The first chapter with a status window in it.
    private static func cards(in book: BookInfo, _ model: AppModel) -> Int? {
        book.chapters.indices.first { i in i > 2 && (try? model.library.chapter(i, of: book))?.tokens.contains { $0.tag == .card } == true }
    }

    // MARK: The loop

    private final class Heard { var lines: [String] = [] }

    /// Everything the shared code waits for has to come back while GTK runs the loop and the frame clock is busy.
    private static func loop(_ model: AppModel) async {
        var frames = 0
        model.wordView.onFrame = { _, _ in frames += 1 }
        model.screen = .reader
        model.wordView.running = true
        check("frames come", await until(3) { frames > 20 }, "\(frames)")

        let from = Desktop.now()
        try? await Task.sleep(for: .milliseconds(200))
        let slept = Desktop.now() - from
        check("a sleep ends on time", slept > 0.19 && slept < 0.3, "\(slept)")

        let number = await Task.detached { 7 }.value
        check("work elsewhere comes back", number == 7)

        var asked = false
        DispatchQueue.main.async { MainActor.assumeIsolated { asked = true } }
        check("the main queue runs", await until(1) { asked })

        var rang = 0.0
        let set = Desktop.now()
        _ = Desktop.after(0.2) { rang = Desktop.now() - set }
        check("a timer rings on time", await until(1) { rang > 0 } && rang > 0.19 && rang < 0.3, "\(rang)")
        var wrong = false
        let stopped = Desktop.after(0.05) { wrong = true }
        stopped.invalidate()
        try? await Task.sleep(for: .milliseconds(120))
        check("a stopped timer stays quiet", !wrong)

        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "echo one; sleep 0.2; echo two"]
        process.standardOutput = pipe
        try? process.run()
        let handle = pipe.fileHandleForReading
        let heard = Heard()
        DispatchQueue.global().async {
            while case let data = handle.availableData, !data.isEmpty {
                let text = String(decoding: data, as: UTF8.self)
                DispatchQueue.main.async { MainActor.assumeIsolated { heard.lines.append(text) } }
            }
            process.waitUntilExit()
            DispatchQueue.main.async { MainActor.assumeIsolated { heard.lines.append("end") } }
        }
        check("another program's lines arrive one by one", await until(3) { heard.lines.last == "end" } && heard.lines.count == 3, "\(heard.lines)")

        let folder = URL(filePath: home!).appending(path: "loop-watch")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var changes = 0
        let events = FolderEvents(folder) { _ in changes += 1 }
        try? "x".write(to: folder.appending(path: "x"), atomically: false, encoding: .utf8)
        check("a folder says it changed", await until(3) { changes > 0 })
        events?.cancel()
        check("frames never stopped", frames > 60, "\(frames)")
        model.wordView.running = false
    }
}
