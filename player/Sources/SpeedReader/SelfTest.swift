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
            case "minimap": ok = await minimap(app)
            case "switch": ok = await chapterSwitch(app)
            case "mapstate": ok = await mapstate(app.model)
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
        let strip = model.minimapView
        // `--no-minimap` is for comparing the two.
        let visible = !args.contains("--no-minimap")
        if model.minimapVisible != visible { model.toggleMinimap() }
        guard await until(1, { visible ? strip.window != nil && strip.layout != nil : strip.window == nil }) else { return false }
        model.keyDownForTest(.up, until: wpm)
        press(49)
        await wait(Reader.rampSeconds + 0.5)
        var shown: [Double] = []
        var weights: [Double] = []
        model.onAdvance = { at in
            shown.append(at)
            weights.append(reader.token.weight)
        }
        // Everything a word change costs, the strip's repaint included, against the moment it's due on screen.
        var costs: [Double] = []
        var late = 0
        var marked = 0
        let frame = model.wordView.onFrame
        model.wordView.onFrame = { at, length in
            let words = shown.count
            let began = CACurrentMediaTime()
            frame?(at, length)
            guard shown.count > words else { return }
            strip.displayIfNeeded()
            costs.append(CACurrentMediaTime() - began)
            if CACurrentMediaTime() > at { late += 1 }
            if strip.current == reader.index { marked += 1 }
        }
        defer { if !visible { model.toggleMinimap() } }
        await wait(seconds)
        model.onAdvance = nil
        model.wordView.onFrame = frame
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
        print(String(
            format: "  minimap %@, mark on the word %d of %d times; work per word %.2f ms typical, %.2f ms worst; %d late for their frame",
            visible ? "visible" : "hidden", marked, shown.count, costs.sorted()[costs.count / 2] * 1000, costs.max()! * 1000, late))
        return reader.wpm == wpm && drift < 1 && marked == shown.count
    }

    // MARK: Anchor

    /// Draw 1,000 words with the app's own view and find the red pixels.
    private static func anchor(_ model: AppModel) async -> Bool {
        guard openBook(model) else { return false }
        let before = model.minimapVisible
        var ok = true
        var targets: Set<CGFloat> = []
        for visible in [true, false] {
            if model.minimapVisible != visible { model.toggleMinimap() }
            await wait(0.5)  // for the reader screen to be laid out
            print(visible ? "minimap on: " : "minimap off:", terminator: " ")
            ok = anchorHolds(model) && ok
            targets.insert(model.wordView.anchorX)
        }
        if model.minimapVisible != before { model.toggleMinimap() }
        return ok && targets.count == 2
    }

    private static func anchorHolds(_ model: AppModel) -> Bool {
        guard let reader = model.reader else { return false }
        reader.jumpChapter(by: -reader.chapterIndex, 0)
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
        guard !centres.isEmpty else { return false }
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

    /// A real mouse event at a point in the strip's own coordinates, through the app's queue.
    private static func mouse(_ type: NSEvent.EventType, in strip: MinimapView, at point: CGPoint) {
        let event = NSEvent.mouseEvent(
            with: type, location: strip.convert(point, to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: strip.window?.windowNumber ?? 0,
            context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
        NSApp.postEvent(event, atStart: false)
    }

    /// The same numbers every run.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    // MARK: Minimap

    private static func minimap(_ app: AppDelegate) async -> Bool {
        let model = app.model
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        guard openBook(model), let reader = model.reader, let window = app.window else { return false }
        let strip = model.minimapView
        // The longest of the first 40 chapters, so there is something to scroll.
        let longest = (0..<min(40, reader.book.chapters.count)).max {
            let count = { (try? model.library.chapter($0, of: reader.book).tokens.count) ?? 0 }
            return count($0) < count($1)
        } ?? 0
        reader.jumpChapter(by: -reader.chapterIndex, 0)
        for n in 1...max(longest, 1) where longest > 0 {
            press(37, "l")
            guard await until(2, { reader.chapterIndex == n }) else { return false }
        }
        check("started in chapter \(longest) of \(reader.book.chapters.count)", reader.chapterIndex == longest)
        guard await until(2, { strip.layout != nil && strip.bounds.height > 100 }), let layout = strip.layout else {
            check("the strip has a layout", false)
            return false
        }
        let tokens = reader.chapter.tokens
        let first = { (i: Int) in tokens.indices.contains(i) ? tokens[i].tag : .pause }
        func neighbour(_ i: Int, _ d: Int) -> Int {
            var at = i + d
            while tokens.indices.contains(at), first(at) == .pause { at += d }
            return at
        }
        check(
            String(format: "the strip is 110 wide and starts 28 below the top (height %.0f of %.0f)", strip.bounds.height, layout.height),
            strip.frame.width == 110 && abs((window.contentView!.bounds.height - strip.convert(.zero, to: nil).y) - 28) < 1
                && layout.height > strip.bounds.height)
        let draws = strip.chapterDraws

        // Dimmed while playing, bright when paused; what's on screen, not only the model.
        func shown() -> Double {
            var view: NSView? = strip
            var alpha = 1.0
            while let v = view {
                alpha *= Double(v.layer?.presentation()?.opacity ?? v.layer?.opacity ?? 1)
                view = v.superview
            }
            return alpha
        }
        check("paused: opacity 1", await until(1) { abs(shown() - 1) < 0.01 })
        press(49)
        check("playing: opacity 0.4", await until(1.5) { reader.playing && abs(shown() - 0.4) < 0.01 } && model.minimapOpacity == 0.4)
        press(49)
        check("paused again: opacity 1", await until(1.5) { !reader.playing && abs(shown() - 1) < 0.01 } && model.minimapOpacity == 1)

        // 500 j/k presses, with the mark checked after each.
        var rng = Seeded(state: 1)
        // Jump far so the mark starts at the edge of the view, where moving on makes the strip scroll.
        func settle(at target: Int) async {
            reader.jump(to: target)
            press(40, "k")
            _ = await until(1) { reader.index != target }
            press(38, "j")
            _ = await until(1) { reader.index == target }
        }
        await settle(at: 0)
        await settle(at: tokens.count / 2)
        var good = 0
        var offsets = Set<Int>()
        // Runs in one direction, mostly forward, so the strip has to scroll; a coin flip each time would stay put.
        var forward = true
        var run = 0
        for n in 0..<500 {
            if run == 0 {
                forward = Int.random(in: 0..<10, using: &rng) < 7
                run = Int.random(in: 1...60, using: &rng)
            }
            run -= 1
            let want = neighbour(reader.index, forward ? 1 : -1)
            press(forward ? 40 : 38, forward ? "k" : "j")
            guard await until(1, { reader.index == want }) else {
                print("    press \(n): wanted \(want), at \(reader.index)")
                continue
            }
            guard let centre = layout.rects(ofToken: reader.index).first.map({ CGPoint(x: $0.midX, y: $0.midY - strip.offset) }) else { continue }
            offsets.insert(Int(strip.offset))
            if strip.markRects.contains(where: { $0.contains(centre) }) && strip.bounds.contains(centre) {
                good += 1
            } else {
                print("    press \(n): index \(reader.index) centre \(centre) offset \(strip.offset) marks \(strip.markRects)")
            }
        }
        print("  \(good) of 500 presses left the mark on the word, in view (\(offsets.count) scroll positions)")
        check("every press left the mark on its word", good == 500 && offsets.count > 3)

        // 20 clicks, each from a different scroll position, starting while reading.
        var clicks = 0
        var saved = 0
        var seen = Set<Int>()
        for n in 0..<20 {
            let target = tokens.indices.filter { first($0) != .pause }.randomElement(using: &rng)!
            await settle(at: target)
            press(49)
            guard await until(1, { reader.playing }) else { continue }
            let point = CGPoint(
                x: CGFloat.random(in: 0..<strip.bounds.width, using: &rng),
                y: CGFloat.random(in: 0..<strip.bounds.height, using: &rng))
            seen.insert(Int(strip.offset))
            let wanted = layout.token(at: CGPoint(x: point.x, y: point.y + strip.offset))
            mouse(.leftMouseDown, in: strip, at: point)
            mouse(.leftMouseUp, in: strip, at: point)
            if await until(1, { !reader.playing && reader.index == wanted }) {
                clicks += 1
                // The place is written when the button comes up.
                if await until(1, { model.library.loadProgress().places[reader.book.id]?.position == reader.position }) { saved += 1 }
            } else {
                print("    click \(n) at \(point) offset \(strip.offset): wanted \(wanted), got \(reader.index), playing \(reader.playing)")
            }
        }
        print("  \(clicks) of 20 clicks paused on the word under the pointer (\(seen.count) scroll positions), \(saved) saved")
        check("every click picked the word under it, paused", clicks == 20 && seen.count > 5)
        check("every click's mouse up saved the place", saved == 20)

        // A drag from the middle to the top edge: the strip must hold still.
        await settle(at: tokens.count / 2)
        let start = strip.offset
        let route = (0..<10).map { CGPoint(x: 10 + CGFloat($0) * 9, y: strip.bounds.height * 0.5 - CGFloat($0) * strip.bounds.height * 0.055) }
        var held = true
        var followed = 0
        mouse(.leftMouseDown, in: strip, at: route[0])
        for (i, p) in route.enumerated() {
            if i > 0 { mouse(.leftMouseDragged, in: strip, at: p) }
            let wanted = layout.token(at: CGPoint(x: p.x, y: p.y + start))
            if await until(1, { reader.index == wanted }) { followed += 1 }
            held = held && strip.offset == start
        }
        let last = layout.token(at: CGPoint(x: route[9].x, y: route[9].y + start))
        mouse(.leftMouseUp, in: strip, at: route[9])
        await wait(0.2)
        print("  drag: \(followed) of 10 points followed, offset \(start) -> \(strip.offset) after release")
        check("a drag ends on the word under its last point", followed == 10 && reader.index == last && !reader.playing)
        check("the strip does not slide during the drag", held && start > 0)
        check("the mark is in view once the button is up", strip.bounds.contains(CGPoint(x: strip.markRects[0].midX, y: strip.markRects[0].midY)))

        check("the chapter image was drawn once, not again for any of that", strip.chapterDraws == draws)
        await settle(at: tokens.count / 2)
        check("nothing spills above the strip when it's scrolled", strip.offset > 0 && gapIsClean(window.contentView!, strip))
        return ok
    }

    /// The 28 pt above the strip is one flat colour.
    private static func gapIsClean(_ view: NSView, _ strip: MinimapView) -> Bool {
        guard let image = picture(of: view, detail: 1), let data = image.bitmapData else { return false }
        let left = Int(view.bounds.width - strip.bounds.width) + 1
        func pixel(_ x: Int, _ y: Int) -> [UInt8] {
            let p = data + y * image.bytesPerRow + x * image.samplesPerPixel
            return [p[0], p[1], p[2]]
        }
        let flat = pixel(left, 1)
        return (1..<27).allSatisfy { y in (left..<image.pixelsWide - 1).allSatisfy { pixel($0, y) == flat } }
    }

    // MARK: Chapter switch

    /// `l` and `h` into the book's longest chapter, with nothing loaded ahead,
    /// from key press to everything drawn.
    private static func chapterSwitch(_ app: AppDelegate) async -> Bool {
        let model = app.model
        guard openBook(model), let reader = model.reader, let window = app.window else { return false }
        if !model.minimapVisible { model.toggleMinimap() }
        let chapters = reader.book.chapters
        let longest = chapters.indices.dropFirst().dropLast().max { chapters[$0].words < chapters[$1].words }!
        var ok = true
        for (name, key, from) in [("l", Key.nextChapter, longest - 1), ("h", .previousChapter, longest + 1)] {
            var times: [Double] = []
            for _ in 0..<10 {
                reader.jumpChapter(by: from - reader.chapterIndex, 0)
                _ = model.keyDown(.up, isRepeat: true)  // so the app has caught up with where the reader is
                await wait(0.3)  // let any loading ahead finish, then throw it away
                model.forgetChaptersForTest()
                let draws = model.minimapView.chapterDraws
                let began = CACurrentMediaTime()
                _ = model.keyDown(key, isRepeat: false)
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                CATransaction.flush()
                times.append((CACurrentMediaTime() - began) * 1000)
                ok = ok && reader.chapterIndex == longest && model.wordView.token == reader.chapter.tokens[0]
                    && model.minimapView.chapterDraws == draws + 1 && model.minimapView.current == 0
            }
            print(String(
                format: "%@ into \"%@\" (%d words), nothing loaded ahead: %.1f ms typical, %.1f ms worst of 10",
                name, chapters[longest].title, chapters[longest].words, times.sorted()[5], times.max()!))
            ok = ok && times.max()! < 100
        }
        return ok
    }

    // MARK: Map state

    /// `--phase hide` hides the map and quits; `--phase check` finds it hidden, then shows it.
    private static func mapstate(_ model: AppModel) async -> Bool {
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        let hidden = { model.library.loadProgress().minimapHidden }
        if value("--phase") == "hide" {
            let places = model.library.loadProgress().places
            check("it starts visible", model.minimapVisible)
            model.toggleMinimap()
            check("with no book open, toggling saves at once", hidden() == true && model.library.loadProgress().places == places)
            model.toggleMinimap()
            check("and toggling back saves again", hidden() == false)
            guard openBook(model) else { return false }
            press(46, "m")
            check("m hides it", await until(1) { !model.minimapVisible })
            check("and writes that down", await until(1) { hidden() == true })
            check("without touching a reading place", model.library.loadProgress().places == places)
            return ok
        }
        check("it opens hidden", !model.minimapVisible)
        guard openBook(model) else { return false }
        await wait(0.5)
        check("with no strip on screen", model.minimapView.window == nil)
        press(46, "m")
        check("m shows it again", await until(1) { model.minimapVisible })
        check("on screen at 110 wide", await until(1) { model.minimapView.window != nil && model.minimapView.frame.width == 110 })
        check("and writes that down", await until(1) { hidden() == false })
        return ok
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
        // The smallest window the app allows, paused, so the footer hint is on show.
        app.window.setContentSize(NSSize(width: 640, height: 440))
        reader.jumpChapter(by: -reader.chapterIndex, 0)
        reader.jump(to: 60)
        press(126)
        await wait(0.8)
        recorder.still(dir.appending(path: "min-size.png"))
        return true
    }

    // MARK: Demo

    /// A scripted read, filmed to `--out` with stills beside it. One story: play, pause, step, click,
    /// change chapter, hide and show the map, then read into a status window. Each state holds about a second.
    private static func demo(_ app: AppDelegate) async -> Bool {
        let model = app.model
        guard let out = value("--out").map({ URL(filePath: $0) }), let view = app.window.contentView,
            let recorder = try? Recorder(view: view, to: out)
        else { return false }
        func still(_ name: String) { recorder.still(out.deletingLastPathComponent().appending(path: "\(name).png")) }
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            if !passed { print("  FAIL \(what)") }
            ok = ok && passed
        }
        // The film starts with the minimap showing, whatever an earlier run left behind.
        if !model.minimapVisible { model.toggleMinimap() }
        recorder.start()
        await wait(1.5)
        still("1-library")
        guard openBook(model), let reader = model.reader, let (chapter, card) = firstCard(model, reader) else { return false }
        let strip = model.minimapView
        reader.jumpChapter(by: chapter - reader.chapterIndex, 0)
        while reader.index < card - 34 { reader.skipForTest() }
        guard await until(2, { model.minimapVisible && strip.window != nil && strip.layout != nil && strip.bounds.height > 100 }),
            let layout = strip.layout
        else { return false }
        await wait(1)
        press(49)  // read: the strip dims
        await wait(3)
        check("playing", reader.playing)
        still("2-reading")
        press(49)  // pause: the strip lights up
        check("paused", await until(1) { !reader.playing })
        await wait(1.5)
        still("3-paused")

        // Five words on, three back, 0.35 s apart. Blank pauses don't count as a step.
        let tokens = reader.chapter.tokens
        func neighbour(_ i: Int, _ d: Int) -> Int {
            var at = i + d
            while tokens.indices.contains(at), tokens[at].tag == .pause { at += d }
            return at
        }
        var stepped = true
        for forward in [true, true, true, true, true, false, false, false] {
            let want = neighbour(reader.index, forward ? 1 : -1)
            press(forward ? 40 : 38, forward ? "k" : "j")
            stepped = await until(1) { reader.index == want } && !reader.playing && stepped
            await wait(0.35)
        }
        check("k five times and j three times moved one word each", stepped)
        await wait(0.65)
        still("5-stepping")

        // A click a third of the way down the strip.
        let point = CGPoint(x: strip.bounds.width / 2, y: strip.bounds.height / 3)
        let wanted = layout.token(at: CGPoint(x: point.x, y: point.y + strip.offset))
        mouse(.leftMouseDown, in: strip, at: point)
        mouse(.leftMouseUp, in: strip, at: point)
        check("the click moved to the word under it, paused", await until(1.5) { reader.index == wanted && !reader.playing })
        await wait(1.2)
        still("6-clicked")

        let here = reader.chapterIndex
        press(37, "l")
        check("l went to the next chapter", await until(1.5) { reader.chapterIndex == here + 1 })
        await wait(1.2)
        press(4, "h")
        check("h came back", await until(1.5) { reader.chapterIndex == here })
        await wait(1.2)
        press(46, "m")
        check("m hid the strip", await until(1.5) { !model.minimapVisible && strip.window == nil })
        await wait(1)
        still("7-hidden")
        press(46, "m")
        check("m showed it again", await until(1.5) { model.minimapVisible && strip.window != nil })
        await wait(1)

        // Back to the status window to finish the story.
        reader.jumpChapter(by: chapter - reader.chapterIndex, 0)
        while reader.index < card - 20 { reader.skipForTest() }
        await wait(0.5)
        press(49)
        let reached = await until(30) { reader.token.tag == .card }
        await wait(1)
        still("4-card")
        let left = await until(20) { reader.token.tag != .card }
        await wait(2)
        press(49)
        await wait(1)
        press(53)
        await wait(1)
        await recorder.stop()
        return reached && left && ok
    }
}

extension AppModel {
    fileprivate func keyDownForTest(_ key: Key, until wpm: Int) {
        guard let reader else { return }
        for _ in 0..<40 where reader.wpm != wpm { _ = keyDown(reader.wpm < wpm ? .up : .down, isRepeat: false) }
    }
}
