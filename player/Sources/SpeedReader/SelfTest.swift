import AppKit
import PlayerCore

/// Checks that need the real window, display link and event queue. Run with
/// `Speed Reader --selftest <name>`; see scripts/prove.
enum SelfTest {
    private static let args = CommandLine.arguments
    static var requested: Bool { args.contains("--selftest") || args.contains("--launch-log") }

    private static func value(_ flag: String) -> String? {
        args.firstIndex(of: flag).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
    }

    static func run(_ app: AppDelegate) {
        if args.contains("--launch-log") { return logLaunch(app) }
        guard let name = value("--selftest") else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            let ok: Bool
            switch name {
            case "timing": ok = await timing(app.model)
            case "anchor": ok = await anchor(app.model)
            case "keys": ok = await keys(app.model)
            case "resume": ok = await resume(app.model)
            case "reimport": ok = reimport(app.model)
            case "looks": ok = await looks(app)
            case "demo": ok = await demo(app)
            default:
                print("unknown self-test \(name)")
                ok = false
            }
            print(ok ? "PASS \(name)" : "FAIL \(name)")
            fflush(stdout)
            if ok { NSApp.terminate(nil) } else { exit(1) }
        }
    }

    // MARK: Launch

    private static var launchLink: CADisplayLink?
    private static var frames = 0

    private static func logLaunch(_ app: AppDelegate) {
        launchLink = app.window.contentView?.displayLink(target: LaunchProbe.shared, selector: #selector(LaunchProbe.frame))
        launchLink?.add(to: .main, forMode: .common)
    }

    final class LaunchProbe: NSObject {
        static let shared = LaunchProbe()
        /// The second frame: the first with the library drawn is on screen by then.
        @objc func frame(_: CADisplayLink) {
            SelfTest.frames += 1
            guard SelfTest.frames == 2 else { return }
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
            sysctl(&query, 4, &info, &size, nil, 0)
            let start = info.kp_proc.p_starttime
            let began = Double(start.tv_sec) + Double(start.tv_usec) / 1e6
            print("launch_ms \(Int((Date().timeIntervalSince1970 - began) * 1000))")
            fflush(stdout)
            NSApp.terminate(nil)
        }
    }

    // MARK: Helpers

    private static func press(_ code: UInt16, _ chars: String = "", up: Bool = true) {
        send(.keyDown, code, chars)
        if up { send(.keyUp, code, chars) }
    }

    /// Through the app's event queue, so the real key handling runs.
    private static func send(_ type: NSEvent.EventType, _ code: UInt16, _ chars: String) {
        let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: NSApp.windows.first?.windowNumber ?? 0, context: nil, characters: chars,
            charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        NSApp.postEvent(event, atStart: false)
    }

    private static func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private static func until(_ limit: Double, _ done: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + limit
        while !done() {
            if CACurrentMediaTime() > end { return false }
            await wait(0.005)
        }
        return true
    }

    private static func openBook(_ model: AppModel) -> Bool {
        let wanted = value("--book") ?? ""
        guard let book = model.books.first(where: { wanted.isEmpty || $0.id.hasPrefix(wanted) }) else {
            print("no book \(wanted)")
            return false
        }
        model.open(book)
        return model.reader != nil
    }

    // MARK: Timing

    /// Read for `--seconds` and compare every word change with the formula.
    private static func timing(_ model: AppModel) async -> Bool {
        let seconds = Double(value("--seconds") ?? "") ?? 120
        guard openBook(model), let reader = model.reader, let wpm = Int(value("--wpm") ?? "300") else { return false }
        model.keyDownForTest(.up, until: wpm)
        press(49)
        await wait(Reader.rampSeconds + 0.5)
        var shown: [Double] = []
        var weights: [Double] = []
        model.onAdvance = { at in
            shown.append(at)
            weights.append(reader.token.weight)
        }
        await wait(seconds)
        model.onAdvance = nil
        guard reader.playing, shown.count > 50 else { return false }
        let unit = 60 / Double(reader.wpm)
        var expected = 0.0
        var offsets: [Double] = []
        for i in 1..<shown.count {
            expected += weights[i - 1] * unit
            offsets.append(shown[i] - shown[0] - expected)
        }
        let measured = shown.last! - shown[0]
        let drift = abs(measured - expected) / expected * 100
        let worst = offsets.map(abs).max()! * 1000
        print(String(
            format: "%d wpm: %d words in %.3f s, formula says %.3f s, drift %.4f%%, worst single word %.1f ms off",
            reader.wpm, shown.count, measured, expected, drift, worst))
        return reader.wpm == wpm && drift < 1
    }

    // MARK: Anchor

    /// Draw 1,000 words with the app's own view and find the red pixels.
    private static func anchor(_ model: AppModel) async -> Bool {
        guard openBook(model), let reader = model.reader else { return false }
        await wait(0.5)  // for the reader screen to be laid out
        let view = model.wordView
        view.layoutSubtreeIfNeeded()
        guard view.bounds.width > 100 else { return false }
        // Finer than the screen, so thin serifs aren't lost to anti-aliasing.
        let detail = 4.0
        var centres: [Double] = []
        var planned: Set<String> = []
        var strings: [String] = []
        var anchors: [String: Int] = [:]
        while centres.count < 1000, reader.chapterIndex < 5 {
            for token in reader.chapter.tokens where ![.pause, .card].contains(token.tag) && centres.count < 1000 {
                guard token.text.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains) else { continue }
                view.token = token
                guard let image = picture(of: view, detail: detail), let centre = redCentre(image).map({ $0 / detail }) else {
                    print("no red letter in \(token.text)")
                    return false
                }
                centres.append(centre)
                strings.append(token.text)
                anchors[token.text] = token.anchor
                planned.insert(String(format: "%.1f", view.anchorX))
            }
            reader.jumpChapter(by: 1, 0)
        }
        let target = view.anchorX
        let (low, high) = (centres.min()!, centres.max()!)
        let off = centres.map { abs($0 - target) }.max()!
        let worst = strings[centres.firstIndex { abs($0 - target) == off }!]
        print(String(
            format: "%d words: target x %.1f pt, measured %.2f to %.2f, furthest %.2f pt (%@), %d target position(s)",
            centres.count, target, low, high, off, worst as NSString, planned.count))
        if args.contains("--letters") {
            var by: [String: [Double]] = [:]
            for (text, x) in zip(strings, centres) {
                let t = Token(text: text, anchor: anchors[text]!)
                by[(text as NSString).substring(with: t.anchorRange), default: []].append(x - target)
            }
            for (letter, d) in by.sorted(by: { $0.key < $1.key }) {
                print(String(format: "  %@  n=%d  %.2f to %.2f", letter, d.count, d.min()!, d.max()!))
            }
        }
        return centres.count == 1000 && planned.count == 1 && off < 0.1
    }

    private static func picture(of view: NSView, detail: Double) -> NSBitmapImageRep? {
        let (w, h) = (Int(view.bounds.width * detail), Int(view.bounds.height * detail))
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        image?.size = view.bounds.size
        if let image { view.cacheDisplay(in: view.bounds, to: image) }
        return image
    }

    /// Middle of the red letter in image pixels, its edges placed within a
    /// pixel by how strongly the edge columns are tinted.
    private static func redCentre(_ image: NSBitmapImageRep) -> Double? {
        guard let data = image.bitmapData else { return nil }
        let (w, h, row, px) = (image.pixelsWide, image.pixelsHigh, image.bytesPerRow, image.samplesPerPixel)
        var columns = [Int](repeating: 0, count: w)
        for y in h / 4..<h * 3 / 5 {
            for x in w / 5..<w * 3 / 4 {
                let p = data + y * row + x * px
                // Only the anchor is more red than blue; the background is 16 the other way.
                columns[x] = max(columns[x], Int(p[0]) - Int(p[2]) + 16)
            }
        }
        guard let peak = columns.max(), peak > 40 else { return nil }
        let strong = Int(Double(peak) * 0.35)
        guard let l = columns.firstIndex(where: { $0 >= strong }), let r = columns.lastIndex(where: { $0 >= strong }) else { return nil }
        func partial(_ x: Int) -> Double {
            columns.indices.contains(x) ? min(max(Double(columns[x]) / Double(peak), 0), 1) : 0
        }
        let left = Double(l) + (1 - partial(l)) - partial(l - 1)
        let right = Double(r) + partial(r) + partial(r + 1)
        return (left + right) / 2
    }

    // MARK: Keys

    private static func keys(_ model: AppModel) async -> Bool {
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        guard openBook(model), let reader = model.reader else { return false }
        reader.jumpChapter(by: -reader.chapterIndex, 0)

        press(49)
        check("Space plays", await until(1) { reader.playing })
        check("the screen is kept awake while reading", model.keepingAwake)
        await wait(6)
        press(49)
        check("Space pauses", await until(1) { !reader.playing })
        check("pausing shows the paragraph", model.peek != nil)
        check("the screen may sleep again when paused", !model.keepingAwake)

        let (sentence, at) = (reader.token.sentence, reader.index)
        press(123)
        check("← goes back a sentence", await until(1) { reader.index < at } && reader.token.sentence >= sentence - 1)

        press(126)
        check("↑ is +25 wpm", await until(1) { reader.wpm == 325 })
        press(125)
        press(125)
        check("↓ is -25 wpm", await until(1) { reader.wpm == 275 })
        press(126)

        // Chapters: h and l, with and without Shift.
        for (prev, next) in [("h", "l"), ("H", "L")] {
            press(37, next)
            check("\(next) goes to the next chapter", await until(1) { reader.chapterIndex == 1 && reader.index == 0 })
            press(4, prev)
            check("\(prev) goes to the previous chapter", await until(1) { reader.chapterIndex == 0 && reader.index == 0 })
        }

        // Words: the one before or after, skipping blank pauses.
        func neighbour(_ i: Int, _ d: Int) -> Int {
            var at = i + d
            while reader.chapter.tokens.indices.contains(at), reader.chapter.tokens[at].tag == .pause { at += d }
            return at
        }
        reader.jump(to: 40)
        for (back, forward) in [("j", "k"), ("J", "K")] {
            let here = reader.index
            press(40, forward)
            check("\(forward) steps one word forward", await until(1) { reader.index == neighbour(here, 1) } && !reader.playing)
            press(38, back)
            check("\(back) steps one word back", await until(1) { reader.index == here } && !reader.playing)
        }
        for (code, key, d) in [(40, "k", 1), (38, "j", -1)] {
            press(49)
            _ = await until(1) { reader.playing }
            let here = reader.index
            press(UInt16(code), key)
            check("\(key) while playing pauses and steps one word", await until(1) { !reader.playing } && reader.index == neighbour(here, d))
        }

        // Edges, started in chapter 1 so a stray chapter jump would show.
        reader.jumpChapter(by: 1, 0)
        reader.jump(to: 0)
        let (firstWord, last) = (reader.index, { reader.jump(to: .max); defer { reader.jump(to: 0) }; return reader.index }())
        press(38, "j")
        await wait(0.15)
        check("j at the first word does nothing", reader.chapterIndex == 1 && reader.index == firstWord)
        reader.jump(to: .max)
        check("the last word is not the closing pause", reader.index == last && reader.token.tag != .pause)
        press(40, "k")
        await wait(0.15)
        check("k at the last word does nothing", reader.chapterIndex == 1 && reader.index == last)

        reader.jump(to: 5)
        let mid = reader.index
        press(33, "[")
        press(30, "]")
        await wait(0.15)
        check("[ and ] do nothing", reader.chapterIndex == 1 && reader.index == mid)
        reader.jumpChapter(by: -1, 0)

        check("the map starts visible", model.minimapVisible)
        press(46, "m")
        check("m hides the map", await until(1) { !model.minimapVisible })
        press(46, "M")
        check("M shows it again", await until(1) { model.minimapVisible })

        // Cards: find the first in the book and arrive at it by reading.
        guard let (chapter, first) = firstCard(model, reader) else {
            check("book has a status window", false)
            return false
        }
        reader.jumpChapter(by: chapter - reader.chapterIndex, 0)
        reader.jump(to: first - 1)
        let before = reader.index
        check("the word before the status window is a word", before < first && reader.token.tag != .card)
        press(40, "k")
        check("k onto the status window shows it paused", await until(1) { reader.index == first } && reader.token.tag == .card && !reader.playing && model.token?.tag == .card)
        press(40, "k")
        check("k again moves past it", await until(1) { reader.index > first } && reader.token.tag != .card)
        func arrive() async -> Bool {
            if reader.playing { press(49) }
            _ = await until(2) { !reader.playing }
            reader.jumpChapter(by: chapter - reader.chapterIndex, 0)
            if reader.index > first { reader.jumpChapter(by: 0, 0) }
            while reader.index < first - 3 { reader.skipForTest() }
            press(49)
            return await until(8) { reader.token.tag == .card && reader.index == first }
        }
        check("status window shows as a card", await arrive() && model.token?.tag == .card)
        let due = reader.token.weight * 60 / Double(reader.wpm)
        let began = CACurrentMediaTime()
        let moved = await until(due + 2) { reader.index != first }
        let took = CACurrentMediaTime() - began
        check(String(format: "card moves on by itself (%.2f s, formula %.2f s)", took, due), moved && abs(took - due) < 0.1)

        check("back at the card", await arrive())
        await wait(0.5)
        press(49)
        check("tapping Space skips the card", await until(0.4) { reader.index != first } && reader.playing)

        check("back at the card", await arrive())
        press(49, up: false)
        await wait(due + 1.5)
        check("holding Space keeps the card open", reader.index == first && model.holding)
        send(.keyUp, 49, "")
        check("letting go lets it finish", await until(due + 1) { reader.index != first })

        press(53)
        check("Esc returns to the library", await until(1) { model.screen == .library })
        check("with the book just read selected", model.books[model.selected].id == reader.book.id)
        return ok
    }

    private static func firstCard(_ model: AppModel, _ reader: Reader) -> (chapter: Int, token: Int)? {
        for c in 0..<min(40, reader.book.chapters.count) {
            if let t = try? model.library.chapter(c, of: reader.book).tokens.firstIndex(where: { $0.tag == .card }), t > 3 {
                return (c, t)
            }
        }
        return nil
    }

    // MARK: Resume

    /// `--phase read` reads a little then quits; `--phase check` reopens.
    private static func resume(_ model: AppModel) async -> Bool {
        guard openBook(model), let reader = model.reader else { return false }
        if value("--phase") == "read" {
            press(37, "l")
            press(37, "l")
            press(49)
            await wait(7.3)
            // Quit while still reading, the hardest case.
        }
        print("place: chapter \(reader.chapterIndex) token \(reader.index) \"\(reader.token.text)\" playing \(reader.playing)")
        return true
    }

    // MARK: Re-import

    /// Places saved against `--before` (packs made with the cleaner off) must
    /// land in the same paragraph of the current packs.
    private static func reimport(_ model: AppModel) -> Bool {
        guard let before = value("--before").map({ Library(root: URL(filePath: $0)) }) else { return false }
        func letters(_ chapter: Chapter, _ p: Int) -> String {
            let text = chapter.tokens[chapter.range(ofParagraph: p)].map(\.text).joined(separator: " ")
            return String(text.lowercased().unicodeScalars.filter { $0.properties.isAlphabetic })
        }
        var ok = !model.books.isEmpty
        for book in model.books {
            guard let old = before.books().first(where: { $0.id == book.id }) else { return false }
            var cache: [Int: Chapter] = [:]
            let load = { (i: Int) -> Chapter? in
                if cache[i] == nil { cache[i] = try? model.library.chapter(i, of: book) }
                return cache[i]
            }
            var (same, shifted, moved, gone, wrong) = (0, 0, 0, 0, 0)
            for c in stride(from: 0, to: old.chapters.count, by: max(old.chapters.count / 60, 1)) {
                guard let chapter = try? before.chapter(c, of: old) else { return false }
                cache = cache.filter { abs($0.key - c) < 8 }
                for token in stride(from: 0, to: chapter.tokens.count, by: 97) where chapter.tokens[token].tag != .pause {
                    let place = Position(chapter: c, in: chapter, token: token)
                    let wanted = letters(chapter, place.paragraph)
                    guard !wanted.isEmpty, let found = place.resolve(in: book, load: load), let now = load(found.chapter) else { continue }
                    let p = now.tokens[found.token].paragraph
                    if letters(now, p) == wanted {
                        same += 1
                        // Such as a footnote digit that was glued to it.
                        let word = now.tokens[found.token].text
                        if word != chapter.tokens[token].text {
                            shifted += 1
                            print("    cleaned word: ch \(c) ¶\(p) \"\(chapter.tokens[token].text)\" -> \"\(word)\" in \"\(now.tokens[now.range(ofParagraph: p)].map(\.text).joined(separator: " ").suffix(90))\"")
                        }
                        if found.chapter != c || p != place.paragraph { moved += 1 }
                    } else if now.paragraphs.indices.contains(where: { letters(now, $0) == wanted }) {
                        wrong += 1
                        if wrong < 4 { print("    wrong: ch \(c) ¶\(place.paragraph) \(place.context.prefix(8)) -> \(now.tokens[found.token].text)") }
                    } else {
                        gone += 1
                    }
                }
            }
            print("  \(book.title): \(same) places in the same paragraph (\(shifted) where the word itself was cleaned, \(moved) had moved), \(wrong) wrong, \(gone) in text the cleaner removes or rewrites")
            ok = ok && wrong == 0 && same > 500
        }
        return ok
    }

    // MARK: Looks

    /// Stills of the hardest things to fit: the biggest card, the longest
    /// word, a system message. For checking by eye.
    private static func looks(_ app: AppDelegate) async -> Bool {
        let model = app.model
        guard let dir = value("--out").map({ URL(filePath: $0) }), let view = app.window.contentView,
            let recorder = try? Recorder(view: view, to: dir.appending(path: "unused.mp4")),
            openBook(model), let reader = model.reader
        else { return false }
        func furthest(_ score: (Token) -> Int) -> (Int, Int)? {
            var best = (0, 0, 0)
            for c in 0..<min(reader.book.chapters.count, 300) {
                guard let tokens = try? model.library.chapter(c, of: reader.book).tokens else { continue }
                for (t, token) in tokens.enumerated() where score(token) > best.0 { best = (score(token), c, t) }
            }
            return best.0 > 0 ? (best.1, best.2) : nil
        }
        let picks: [(String, (Token) -> Int)] = [
            ("big-card", { $0.tag == .card ? $0.text.count : 0 }),
            ("long-word", { $0.tag == .card ? 0 : $0.text.count }),
            ("system", { $0.tag == .system && $0.sentence > 3 && $0.text.count < 12 ? $0.text.count : 0 }),
        ]
        for (name, score) in picks {
            guard let (c, t) = furthest(score) else { continue }
            reader.jumpChapter(by: c - reader.chapterIndex, 0)
            while reader.index < t { reader.skipForTest() }
            press(126)  // any key, to redraw
            await wait(0.6)
            recorder.still(dir.appending(path: "\(name).png"))
        }
        return true
    }

    // MARK: Demo

    /// A scripted read, filmed to `--out` with stills beside it.
    private static func demo(_ app: AppDelegate) async -> Bool {
        let model = app.model
        guard let out = value("--out").map({ URL(filePath: $0) }), let view = app.window.contentView,
            let recorder = try? Recorder(view: view, to: out)
        else { return false }
        func still(_ name: String) { recorder.still(out.deletingLastPathComponent().appending(path: "\(name).png")) }
        recorder.start()
        await wait(1.5)
        still("1-library")
        guard openBook(model), let reader = model.reader, let (chapter, card) = firstCard(model, reader) else { return false }
        reader.jumpChapter(by: chapter - reader.chapterIndex, 0)
        while reader.index < card - 34 { reader.skipForTest() }
        press(126)
        await wait(1.2)
        press(49)  // read
        await wait(4)
        still("2-reading")
        press(123)  // rewind while reading
        await wait(3)
        press(49)  // pause: the paragraph fades in
        await wait(3)
        still("3-paused")
        press(49)
        let reached = await until(30) { reader.token.tag == .card }
        await wait(1)
        still("4-card")
        let left = await until(20) { reader.token.tag != .card }
        await wait(3)
        press(49)
        await wait(2)
        press(53)
        await wait(1.5)
        await recorder.stop()
        return reached && left
    }
}

extension AppModel {
    fileprivate func keyDownForTest(_ key: Key, until wpm: Int) {
        guard let reader else { return }
        for _ in 0..<40 where reader.wpm != wpm { _ = keyDown(reader.wpm < wpm ? .up : .down, isRepeat: false) }
    }
}
