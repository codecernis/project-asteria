import AppKit
import PlayerCore

extension SelfTest {
    /// Read for `--seconds` and compare every word change with the formula.
    static func timing(_ model: AppModel) async -> Bool {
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
}
