import AppKit
import PlayerCore

extension SelfTest {
    /// A real click at a point in a view's own coordinates, through the app's queue.
    static func click(_ view: NSView, at point: CGPoint) async {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            // SwiftUI's gestures want the two a moment apart.
            await wait(0.05)
            let event = NSEvent.mouseEvent(
                with: type, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: view.window?.windowNumber ?? 0,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
            NSApp.postEvent(event, atStart: false)
        }
    }

    /// Space and `m`: a tap and a hold of each, and what ⌘ or Esc does to a hold.
    static func tap(_ app: AppDelegate) async -> Bool {
        let model = app.model
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        guard openBook(model), let reader = model.reader, let content = app.window.contentView else { return false }
        reader.jumpChapter(by: -reader.chapterIndex, 0)
        reader.jump(to: 60)
        if !model.minimapVisible { model.toggleMinimap() }

        // Space.
        let began = CACurrentMediaTime()
        send(.keyDown, 49, " ")
        check("Space down plays at once", await until(0.2) { reader.playing })
        print(String(format: "      %.0f ms from key to playing", (CACurrentMediaTime() - began) * 1000))
        send(.keyUp, 49, " ")
        await wait(Reader.rampSeconds + 0.5)
        check("letting go of the key that started it changes nothing", reader.playing && !reader.slowed)
        send(.keyDown, 49, " ")
        check("Space down while playing is half speed from the start", await until(0.2) { reader.slowed && model.slowed })
        await wait(0.05)
        send(.keyUp, 49, " ")
        check("a tap pauses", await until(0.5) { !reader.playing } && !model.slowed)

        press(49)
        await wait(0.4)
        send(.keyDown, 49, " ")
        await wait(Reader.holdSeconds + 0.3)
        check("a hold is still half speed after the threshold", reader.slowed && reader.playing)
        send(.keyUp, 49, " ")
        check("letting go returns to full speed and keeps playing", await until(0.2) { !reader.slowed && !model.slowed } && reader.playing)

        // ⌘ pressed mid-hold: the key-up arrives with ⌘ on it, or not at all.
        send(.keyDown, 49, " ")
        _ = await until(0.2) { reader.slowed }
        await wait(0.3)
        send(.keyUp, 49, " ", .command)
        check("a Space key-up with ⌘ held still ends the hold", await until(0.2) { !reader.slowed } && reader.playing)
        send(.keyDown, 49, " ")
        _ = await until(0.2) { reader.slowed }
        await wait(0.3)
        send(.flagsChanged, 55, "", .command)
        check("⌘ going down ends the hold too", await until(0.2) { !reader.slowed } && reader.playing)
        send(.keyUp, 49, " ")
        send(.flagsChanged, 55, "")
        await wait(0.1)
        check("and the late key-up does nothing", reader.playing && !reader.slowed)
        press(49)
        check("paused again", await until(0.5) { !reader.playing })

        // m: a tap toggles the map.
        let shown = model.minimapVisible
        press(46, "m")
        check("m tap hides the map", await until(0.5) { model.minimapVisible != shown } && !model.zoomVisible)
        await wait(0.4)
        check("and no zoom follows", !model.zoomVisible)
        press(46, "m")
        check("m tap shows it again", await until(0.5) { model.minimapVisible == shown })

        // m held, with the map hidden and the reader playing.
        press(46, "m")
        _ = await until(0.5) { !model.minimapVisible }
        press(49)
        _ = await until(0.5) { reader.playing }
        let place = reader.index
        await wait(1)
        send(.keyDown, 46, "m")
        await wait(Reader.holdSeconds - 0.12)
        check("before the threshold nothing has happened", !model.zoomVisible && reader.playing)
        check("holding m pauses and shows the zoom", await until(0.5) { model.zoomVisible && !reader.playing })
        await wait(0.2)
        let size = model.zoomView.frame
        let (w, h) = (content.bounds.width, content.bounds.height)
        let box = model.zoomView.convert(model.zoomView.bounds, to: nil)
        check(
            String(format: "the zoom is 64%% x 76%% of the window, centred (%.0f x %.0f in %.0f x %.0f)", size.width, size.height, w, h),
            abs(size.width - w * 0.64) <= 1 && abs(size.height - h * 0.76) <= 1 && abs(box.midX - w / 2) <= 1
                && abs(box.midY - h / 2) <= 1)
        check("the zoom is on screen, laid out, with the current word marked",
            model.zoomView.window != nil && model.zoomView.layout != nil && !model.zoomView.markRects.isEmpty)
        check("it works with the minimap hidden", !model.minimapVisible)

        // Everything but m and Esc is swallowed.
        let (chapter, scale, wpm) = (reader.chapterIndex, model.settings.textScale, reader.wpm)
        let at = reader.index
        for (code, key) in [(49, " "), (4, "h"), (37, "l"), (38, "j"), (40, "k"), (17, "t"), (33, "["), (30, "]")] {
            press(UInt16(code), key)
        }
        for code in [123, 124, 125, 126, 36] { press(UInt16(code)) }
        await wait(0.2)
        check(
            "with the zoom open every other key is swallowed",
            model.zoomVisible && !model.chapterListVisible && !reader.playing && reader.chapterIndex == chapter
                && reader.index == at && model.settings.textScale == scale && reader.wpm == wpm && model.screen == .reader)

        send(.keyUp, 46, "m")
        check("releasing m closes it and plays again", await until(0.3) { !model.zoomVisible && reader.playing })
        check("with the ramp", reader.ramp(at: CACurrentMediaTime()) > 1.4)
        check("from where it stopped", reader.index >= place && reader.index - at < 40)

        // Held again with the map showing, from paused: stays paused.
        press(49)
        _ = await until(0.5) { !reader.playing }
        press(46, "m")
        _ = await until(0.5) { model.minimapVisible }
        send(.keyDown, 46, "m")
        check("it works with the map showing", await until(0.5) { model.zoomVisible })
        let there = reader.index
        send(.keyUp, 46, "m")
        check("released from paused, it stays paused", await until(0.3) { !model.zoomVisible } && !reader.playing && reader.index == there)

        // Esc closes it without resuming and leaves the book open.
        press(49)
        _ = await until(0.5) { reader.playing }
        send(.keyDown, 46, "m")
        _ = await until(0.5) { model.zoomVisible }
        press(53)
        check("Esc closes the zoom", await until(0.3) { !model.zoomVisible })
        send(.keyUp, 46, "m")
        await wait(0.3)
        check("without resuming, and the book stays open", !reader.playing && model.screen == .reader)

        // ⌘ on the key-up of m.
        press(49)
        _ = await until(0.5) { reader.playing }
        send(.keyDown, 46, "m")
        _ = await until(0.5) { model.zoomVisible }
        send(.keyUp, 46, "m", .command)
        check("an m key-up with ⌘ held still closes it", await until(0.3) { !model.zoomVisible } && reader.playing)

        // A click in the zoom jumps there and stays paused after release.
        _ = await foremost(app)
        send(.keyDown, 46, "m")
        _ = await until(0.5) { model.zoomVisible }
        let zoom = model.zoomView
        _ = await until(1) { zoom.layout != nil }
        let before = reader.index
        var target = before
        if let layout = zoom.layout {
            // Another word, a few words away, wholly on screen.
            let here = reader.index
            target = reader.chapter.tokens.indices.first {
                abs($0 - here) > 8 && reader.chapter.tokens[$0].tag != .pause && layout.rects(ofToken: $0).first.map {
                    $0.minY - zoom.offset > 20 && $0.maxY - zoom.offset < zoom.bounds.height - 20
                } == true
            } ?? target
            if let rect = layout.rects(ofToken: target).first {
                await click(zoom, at: CGPoint(x: rect.minX + 3, y: rect.midY - zoom.offset))
            }
        }
        check("a click in the zoom jumps there", await until(0.5) { reader.index == target } && target != before)
        send(.keyUp, 46, "m")
        await wait(0.4)
        check("and it stays paused after release", !model.zoomVisible && !reader.playing && reader.index == target)
        check("the place was saved", model.library.loadProgress().places[reader.book.id]?.position == reader.position)
        return ok
    }
}
