import AppKit
import PlayerCore

extension SelfTest {
    /// Read for `--seconds` and compare every word change with the formula.
    /// `--hold` holds Space down for that long, then reads on at full speed.
    /// `--longest` starts in the book's longest chapter. `--no-minimap` is for comparing the two.
    static func timing(_ model: AppModel) async -> Bool {
        let seconds = Double(value("--seconds") ?? "") ?? 120
        guard openBook(model), let reader = model.reader, let wpm = Int(value("--wpm") ?? "300") else { return false }
        let strip = model.minimapView
        let visible = !args.contains("--no-minimap")
        if model.minimapVisible != visible { model.toggleMinimap() }
        guard await until(1, { visible ? strip.window != nil && strip.layout != nil : strip.window == nil }) else { return false }
        defer { if !visible { model.toggleMinimap() } }
        if args.contains("--longest") {
            let chapters = reader.book.chapters
            reader.go(toChapter: chapters.indices.max { chapters[$0].words < chapters[$1].words }!)
        }
        reader.changeSpeed(by: wpm - reader.wpm, CACurrentMediaTime())
        press(49)
        await wait(Reader.rampSeconds + 0.5)
        // The formula has no slow start in it, and one now follows every status window.
        reader.rampEnabled = false
        // Nobody presses a key for half an hour, which is what nodding off looks like.
        reader.idleSeconds = nil
        guard args.contains("--hold") else { return await measure(model, reader, for: seconds, wpm: Double(wpm), visible) }
        send(.keyDown, 49, " ")
        guard await until(1, { reader.slowed }) else { return false }
        let slow = await measure(model, reader, for: seconds, wpm: Double(wpm) / 2, visible)
        send(.keyUp, 49, " ")
        guard await until(1, { !reader.slowed }), reader.playing else { return false }
        return await measure(model, reader, for: min(seconds, 30), wpm: Double(wpm), visible) && slow
    }

    /// `finished` keeps a run going past `seconds` until it says so (the stress tests ride on an event);
    /// `observe` sees the moment each word is shown.
    static func measure(
        _ model: AppModel, _ reader: Reader, for seconds: Double, wpm: Double, _ visible: Bool,
        until finished: (() -> Bool)? = nil, observe: ((Double) -> Void)? = nil
    ) async -> Bool {
        let strip = model.minimapView
        var shown: [Double] = []
        var weights: [Double] = []
        // Enough for any run here, so the log itself doesn't look like a leak.
        shown.reserveCapacity(40_000)
        weights.reserveCapacity(40_000)
        model.onAdvance = { at in
            observe?(at)
            shown.append(at)
            weights.append(reader.token.weight)
        }
        // Everything a word change costs, the strip's repaint included, against the moment it's due on screen.
        var costs: [Double] = []
        costs.reserveCapacity(40_000)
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
        var memory: [Double] = []
        let end = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < end || !(finished?() ?? true) {
            let left = end - CACurrentMediaTime()
            await wait(left > 0 ? min(60, left) : 0.1)
            memory.append(footprint())
            if seconds >= 120 {
                print(String(format: "  minute %d: %.1f MB, %d words", memory.count, memory.last!, shown.count))
                fflush(stdout)
            }
        }
        model.onAdvance = nil
        model.wordView.onFrame = frame
        guard reader.playing, Double(shown.count) > seconds * wpm / 60 / 3 else {
            print("  stopped after \(shown.count) words, playing \(reader.playing), stop \(reader.stop.map { "\($0)" } ?? "none")")
            return false
        }
        let unit = 60 / wpm
        var expected = 0.0
        var worst = 0.0
        for i in 1..<shown.count {
            expected += weights[i - 1] * unit
            worst = max(worst, abs(shown[i] - shown[0] - expected))
        }
        let measured = shown.last! - shown[0]
        let drift = abs(measured - expected) / expected * 100
        print(String(
            format: "%.0f wpm: %d words in %.3f s, formula says %.3f s, drift %.4f%%, worst single word %.1f ms off",
            wpm, shown.count, measured, expected, drift, worst * 1000))
        print(String(
            format: "  minimap %@, mark on the word %d of %d times; work per word %.2f ms typical, %.2f ms worst; %d late for their frame",
            visible ? "visible" : "hidden", marked, shown.count, costs.sorted()[costs.count / 2] * 1000, costs.max()! * 1000, late))
        var flat = true
        if memory.count >= 10 {
            // The first minutes fill caches; after that a leak would show as a steady climb.
            let (early, last) = (memory[2..<5].max()!, memory.suffix(3).min()!)
            flat = last - early < 10
            print(String(format: "  memory %.1f MB early, %.1f MB at the end: %@", early, last, flat ? "flat" : "GROWING"))
        }
        return drift < 1 && marked == shown.count && flat
    }

    /// What Activity Monitor calls Memory, in MB.
    static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}
