import AppKit
import PlayerCore

extension SelfTest {
    /// A key event with any modifiers, repeat flag and type, into the app's event queue.
    static func spamEvent(_ type: NSEvent.EventType, _ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = [], repeats: Bool = false) {
        guard
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: (NSApp.delegate as? AppDelegate)?.window.windowNumber ?? 0, context: nil, characters: chars,
                charactersIgnoringModifiers: chars.lowercased(), isARepeat: repeats, keyCode: code)
        else { return }
        NSApp.postEvent(event, atStart: false)
    }

    /// Every key the app binds, as (key code, characters).
    static let boundKeys: [(UInt16, String)] = [
        (49, " "), (123, "\u{F702}"), (124, "\u{F703}"), (126, "\u{F700}"), (125, "\u{F701}"), (53, "\u{1B}"), (36, "\r"),
        (4, "h"), (37, "l"), (38, "j"), (40, "k"), (33, "["), (30, "]"), (17, "t"), (46, "m"),
    ]
    /// Keys nothing binds, letters, digits, tab, delete and the function keys.
    static let unboundKeys: [(UInt16, String)] = [
        (0, "a"), (1, "s"), (2, "d"), (3, "f"), (5, "g"), (6, "z"), (7, "x"), (8, "c"), (9, "v"), (11, "b"), (12, "q"), (13, "w"),
        (14, "e"), (15, "r"), (16, "y"), (18, "1"), (19, "2"), (31, "o"), (32, "u"), (34, "i"), (35, "p"), (45, "n"), (48, "\t"),
        (51, "\u{7F}"), (122, "\u{F704}"), (120, "\u{F705}"), (99, "\u{F706}"), (118, "\u{F707}"), (117, "\u{F728}"),
    ]
    /// ⌘ chords that are safe to send: never ⌘Q ⌘W ⌘H ⌘M ⌘O or ⌘⌫, which quit, close, hide, minimise, open a panel or delete.
    static let safeChords: [(UInt16, String, NSEvent.ModifierFlags)] = [
        (24, "+", [.command, .shift]), (24, "=", [.command]), (27, "-", [.command]),
        (37, "l", [.command]), (38, "j", [.command]), (40, "k", [.command]), (17, "t", [.command]), (33, "[", [.command]),
        (30, "]", [.command]), (123, "\u{F702}", [.command]), (124, "\u{F703}", [.command]), (36, "\r", [.command]),
        (0, "a", [.command]), (8, "c", [.command]), (9, "v", [.command]), (6, "z", [.command, .shift]),
    ]

    /// 10,000 random key events from a seeded generator (`--seed N`), through the event queue, with a check after every 100.
    static func stressspam(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let window = app.window!
        let fm = FileManager.default
        let seed = UInt64(value("--seed") ?? "") ?? 1
        let total = Int(value("--events") ?? "") ?? 10_000
        print("seed \(seed), \(total) events")
        fflush(stdout)
        var rng = Seeded(state: seed)
        func random(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &rng) }
        func chance(_ percent: Int) -> Bool { random(1...100) <= percent }
        guard openBook(model), let first = model.reader else { return false }
        let bookID = first.book.id
        let windows = NSApp.windows.filter(\.isVisible).count

        // What the app's key handling saw, and what it used up (the rest goes on to menus, fields and the system).
        var arrived = 0
        var taken = 0
        KeyMonitor.observer = { event, used in
            guard event.window === window else { return }
            arrived += 1
            if used { taken += 1 }
        }
        defer { KeyMonitor.observer = nil }

        var sent = 0
        var held: [(code: UInt16, chars: String, upAt: Int)] = []
        var visits = ["library": 0, "reader": 0, "zoom": 0, "chapter list": 0, "slowed": 0, "playing": 0]
        var opened = 0
        var lastReader: Reader? = first
        var problems: [String] = []
        var checks = 0
        var kinds: [String: Int] = [:]
        var lostUps = 0, lostStuck = 0

        func post(_ type: NSEvent.EventType, _ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = [], repeats: Bool = false) {
            spamEvent(type, code, chars, flags, repeats: repeats)
            sent += 1
        }
        func tapKey(_ key: (UInt16, String), _ flags: NSEvent.ModifierFlags = []) {
            post(.keyDown, key.0, key.1, flags)
            post(.keyUp, key.0, key.1, flags)
        }
        func sample() {
            visits[model.screen == .library ? "library" : "reader", default: 0] += 1
            if model.zoomVisible { visits["zoom", default: 0] += 1 }
            if model.chapterListVisible { visits["chapter list", default: 0] += 1 }
            if model.slowed { visits["slowed", default: 0] += 1 }
            if model.playing { visits["playing", default: 0] += 1 }
            if let now = model.reader, now !== lastReader { opened += 1 }
            lastReader = model.reader
        }
        func releaseAll() {
            for key in held { post(.keyUp, key.code, key.chars) }
            held = []
            post(.flagsChanged, 55, "", [])
        }

        /// Everything has come up: what must be true of the app, whatever was sent.
        func check(_ round: Int) async {
            releaseAll()
            // Longer than a hold (0.25 s), so a pending `m` has settled one way or the other.
            await wait(0.45)
            checks += 1
            var bad: [String] = []
            func need(_ what: String, _ ok: Bool) { if !ok { bad.append(what) } }
            need("no sheet or panel", window.attachedSheet == nil && model.chooser == nil)
            need("no new window (\(NSApp.windows.filter(\.isVisible).map { "\(Swift.type(of: $0)) \($0.title)" }))", NSApp.windows.filter(\.isVisible).count == windows)
            need("the zoom is closed", !model.zoomVisible)
            need("no `m` timer pending", model.mapTimer == nil)
            need("the text size is in range", Settings.textScales.contains(model.settings.textScale))
            need("the speed is in range", Reader.speeds.contains(model.wpm))
            if let reader = model.reader {
                need("on the reader screen", model.screen == .reader)
                need("the chapter is valid (\(reader.chapterIndex) of \(reader.book.chapters.count))", reader.book.chapters.indices.contains(reader.chapterIndex))
                need("the word is valid (\(reader.index) of \(reader.chapter.tokens.count))", reader.chapter.tokens.indices.contains(reader.index))
                need("nothing slowed", !reader.slowed)
                need("no card hold", !reader.holding)
                need("the speed is in range", Reader.speeds.contains(reader.wpm))
                need("the screen is awake exactly while playing", model.keepingAwake == reader.playing)
                if !reader.playing {
                    need("the screen shows the chapter it is on", model.chapterTitle == reader.chapter.title)
                    need("the screen shows the word it is on", model.token == reader.token)
                }
                let position = reader.position
                let there = position.resolve(in: reader.book) { try? model.library.chapter($0, of: reader.book) }
                // The silent pause that ends a paragraph comes back to the word before it.
                let end = reader.chapter.range(ofParagraph: position.paragraph).upperBound
                let expected = reader.token.tag == .pause && reader.index == end ? end - 1 : reader.index
                need("the place resolves (\(reader.index) to \(there?.token ?? -1))", there?.chapter == reader.chapterIndex && there?.token == expected)
            } else {
                need("on the library screen", model.screen == .library)
                need("a book is selected (\(model.selected) of \(model.books.count))", model.books.indices.contains(model.selected))
                need("the screen may sleep", !model.keepingAwake)
            }
            // The saved file.
            let file = model.library.root.appending(path: "progress.json")
            if let data = try? Data(contentsOf: file) {
                if let saved = try? JSONDecoder().decode(Library.Progress.self, from: data) {
                    for (id, place) in saved.places {
                        guard let book = model.books.first(where: { $0.id == id }) ?? model.library.books().first(where: { $0.id == id })
                        else { continue }
                        let there = place.position.resolve(in: book) { try? model.library.chapter($0, of: book) }
                        need("the saved place of \(id) resolves", there != nil && book.chapters.indices.contains(there!.chapter))
                        need("its fraction is 0 to 1", (0...1).contains(place.fraction))
                    }
                } else {
                    need("progress.json decodes", false)
                }
            } else {
                need("progress.json exists once a place was saved", model.progress.places.isEmpty)
            }
            sample()
            if !bad.isEmpty {
                problems += bad.map { "after \(sent) events: \($0)" }
                print("  FAIL check \(round) after \(sent) events: \(bad.joined(separator: "; "))")
                fflush(stdout)
            }
            // A sheet or the chapter list left open would swallow the next keys; carry on from a clean place.
            if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .cancel) }
        }

        var nextCheck = 100
        var round = 0
        while sent < total {
            let inLibrary = model.screen == .library
            let roll = random(1...100)
            if inLibrary && roll <= 60 {
                // Arrows, Return and Space: open books again.
                let pick = [123, 124, 125, 126, 36, 36, 49].randomElement(using: &rng)!
                let key = boundKeys.first { $0.0 == UInt16(pick) }!
                tapKey(key)
                kinds["library keys", default: 0] += 1
            } else if roll <= 34 {
                tapKey(boundKeys.randomElement(using: &rng)!)
                kinds["tap of a bound key", default: 0] += 1
            } else if roll <= 42 {
                tapKey(unboundKeys.randomElement(using: &rng)!)
                kinds["tap of an unbound key", default: 0] += 1
            } else if roll <= 50 {
                // ⌘ goes down (the Mac drops key-ups from here), the chord, ⌘ comes up.
                let chord = safeChords.randomElement(using: &rng)!
                if chance(60) { post(.flagsChanged, 55, "", [.command]) }
                post(.keyDown, chord.0, chord.1, chord.2)
                if chance(50) { post(.keyUp, chord.0, chord.1, chord.2) }
                if chance(60) { post(.flagsChanged, 55, "", []) }
                kinds["⌘ chord", default: 0] += 1
            } else if roll <= 58 {
                // Control or Option with a bound key.
                let key = boundKeys.randomElement(using: &rng)!
                let flags: NSEvent.ModifierFlags = [[.control], [.option], [.control, .option]].randomElement(using: &rng)!
                tapKey(key, flags)
                kinds["⌃ or ⌥ with a bound key", default: 0] += 1
            } else if roll <= 78 {
                // A hold, most often of Space or m, and often overlapping an earlier one.
                let key = chance(70) ? [boundKeys[0], boundKeys[14]].randomElement(using: &rng)! : boundKeys.randomElement(using: &rng)!
                post(.keyDown, key.0, key.1)
                held.append((key.0, key.1, sent + random(2...80)))
                kinds["hold started", default: 0] += 1
            } else if roll <= 86 {
                // Auto-repeat, of a held key if there is one.
                let key = held.randomElement(using: &rng).map { ($0.code, $0.chars) } ?? boundKeys.randomElement(using: &rng)!
                for _ in 0..<random(1...6) { post(.keyDown, key.0, key.1, [], repeats: true) }
                kinds["auto-repeat", default: 0] += 1
            } else if roll <= 93 {
                // A key-up with a modifier held, for a key that is down or not.
                let key = held.randomElement(using: &rng).map { ($0.code, $0.chars) } ?? boundKeys.randomElement(using: &rng)!
                let flags: NSEvent.ModifierFlags = [[.command], [.shift], [.option], [.control], [.command, .shift]].randomElement(using: &rng)!
                post(.keyUp, key.0, key.1, flags)
                held.removeAll { $0.code == key.0 && chance(70) }
                kinds["key-up with a modifier", default: 0] += 1
            } else if roll <= 95 {
                // ⌘ goes down while a key is held and the Mac drops that key's up: only the app's own
                // "⌘ ends every hold" keeps the key from staying down. Judged at once, with nothing else sent.
                let clear = model.reader != nil && !model.zoomVisible && !model.chapterListVisible && window.attachedSheet == nil
                if clear {
                    // Space wants a reader that is playing, to be a slowing hold.
                    if let reader = model.reader, !reader.playing { post(.keyDown, 49, " "); post(.keyUp, 49, " "); await wait(0.1) }
                    let key = chance(50) ? boundKeys[0] : boundKeys[14]
                    await wait(0.1)
                    post(.keyDown, key.0, key.1)
                    await wait(key.0 == 46 ? 0.4 : 0.35)  // past the hold time, so `m` has opened the zoom and Space has slowed
                    post(.flagsChanged, 55, "", [.command])
                    await wait(0.4)
                    lostUps += 1
                    if model.zoomVisible || model.slowed || model.mapTimer != nil {
                        lostStuck += 1
                        problems.append("after \(sent) events: ⌘ down mid-hold, up lost: zoom \(model.zoomVisible), slowed \(model.slowed), timer \(model.mapTimer != nil)")
                        print("  FAIL ⌘ down while \(key.0 == 46 ? "m" : "Space") was held, its up lost, left the zoom \(model.zoomVisible), slowed \(model.slowed), the m timer \(model.mapTimer != nil)")
                    }
                    post(.flagsChanged, 55, "", [])
                    // ⌘ let go of these too. Only when it was pressed: otherwise they're still down.
                    held.removeAll()
                }
                kinds["⌘ down mid-hold, up lost"] = kinds["⌘ down mid-hold, up lost", default: 0] + 1
            } else if roll <= 97 {
                let (code, flags): (UInt16, NSEvent.ModifierFlags) = [(55, [.command]), (56, [.shift]), (58, [.option]), (59, [.control]), (55, [])]
                    .randomElement(using: &rng)!
                post(.flagsChanged, code, "", flags)
                kinds["modifier change"] = kinds["modifier change", default: 0] + 1
            } else {
                post(.keyDown, 53, "\u{1B}")
                post(.keyUp, 53, "\u{1B}")
                kinds["Esc"] = kinds["Esc", default: 0] + 1
            }
            // Holds that are due come up.
            for key in held where key.upAt <= sent { post(.keyUp, key.code, key.chars) }
            held.removeAll { $0.upAt <= sent }
            // Mostly as fast as the queue takes them; now and then long enough for a hold to be a hold.
            let pause = random(1...100)
            if pause <= 2 { await wait(Double(random(260...420)) / 1000) } else if pause <= 40 { await wait(Double(random(1...6)) / 1000) } else { await Task.yield() }
            if sent % 7 == 0 { sample() }
            if sent >= nextCheck {
                nextCheck += 100
                round += 1
                await check(round)
            }
        }
        await check(round + 1)

        print("  sent \(sent) events; \(arrived) reached the window's key handling; \(taken) of those it used up (bound keys), \(arrived - taken) went on")
        print("  what was sent: " + kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        print("  visits (samples): " + visits.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") + "; books opened \(opened)")
        print("  ⌘ down mid-hold with the up lost: \(lostUps) trials judged at once, \(lostStuck) left something stuck")
        print("  \(checks) checks, \(problems.count) problems")
        var ok = problems.isEmpty
        func verdict(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        verdict("the checks every 100 events all held", problems.isEmpty)
        verdict("both screens were visited: library \(visits["library"]!), reader \(visits["reader"]!)", visits["library"]! > 5 && visits["reader"]! > 5)
        verdict("every event sent was delivered to the window: \(arrived) of \(sent)", arrived >= sent - 5)

        // Reading still works: back in a book, Space plays, and the words keep time.
        for _ in 0..<4 where model.chapterListVisible || model.zoomVisible {
            press(53)
            await wait(0.2)
        }
        if model.reader == nil {
            if model.books.contains(where: { $0.id == bookID }) { model.selected = model.books.firstIndex { $0.id == bookID }! }
            press(36)
            _ = await until(2) { model.reader != nil }
        }
        guard let reader = model.reader else {
            verdict("a book opens with Return", false)
            return false
        }
        verdict("no overlay is left over", !model.chapterListVisible && !model.zoomVisible)
        if model.minimapVisible == false { model.toggleMinimap() }
        _ = await until(1) { model.minimapView.window != nil && model.minimapView.layout != nil }
        reader.changeSpeed(by: 600 - reader.wpm, CACurrentMediaTime())
        if reader.playing { press(49); _ = await until(1) { !reader.playing } }
        press(49)
        verdict("Space plays", await until(1) { reader.playing })
        await wait(Reader.rampSeconds + 0.5)
        verdict("the words keep time at 600 wpm (drift, below)", await measure(model, reader, for: 10, wpm: 600, true))
        return ok
    }
}
