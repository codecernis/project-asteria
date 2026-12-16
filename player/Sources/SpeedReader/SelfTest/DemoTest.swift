import AppKit
import PlayerCore

extension SelfTest {
    /// A scripted read, filmed to `--out` with stills beside it. One story: play, pause, step, click,
    /// change chapter, hide and show the map, then read into a status window. Each state holds about a second.
    static func demo(_ app: AppDelegate) async -> Bool {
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
