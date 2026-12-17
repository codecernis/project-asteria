import AppKit
import PlayerCore

extension SelfTest {
    /// Losing focus (another window comes forward, or the app is hidden) pauses, saves and never resumes by itself.
    /// Runs with focus handling on; every other test turns it off.
    static func focus(_ app: AppDelegate) async -> Bool {
        let model = app.model
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        guard openBook(model), let reader = model.reader, let window = app.window else { return false }
        model.ignoresFocus = false
        func foremost() async -> Bool { await SelfTest.foremost(app) }
        guard await foremost() else {
            check("the window is key to begin with", false)
            return false
        }
        reader.jumpChapter(by: -reader.chapterIndex, 0)
        reader.jump(to: 80)
        let saved = { model.library.loadProgress().places[reader.book.id] }

        /// Space starts it; `lose` takes the focus away.
        func trial(_ name: String, _ lose: () async -> Void, _ regain: () async -> Void) async {
            let before = reader.index
            press(49)
            _ = await until(1) { reader.playing }
            await wait(0.8)
            await lose()
            check("\(name): playing stops", await until(1) { !reader.playing })
            check("\(name): the place is saved", await until(1) { saved()?.position == reader.position } && reader.index > before)
            await regain()
            await wait(1)
            check("\(name): it doesn't resume by itself", !reader.playing)
            let stopped = reader.index
            press(49)
            check("\(name): Space then resumes", await until(1) { reader.playing })
            check("\(name): with the ramp", reader.ramp(at: CACurrentMediaTime()) > 1.4)
            await wait(0.3)
            check("\(name): from where it was", reader.index >= stopped)
            press(49)
            _ = await until(1) { !reader.playing }
        }

        let other = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        await trial("another window", {
            other.makeKeyAndOrderFront(nil)
        }, {
            other.orderOut(nil)
            _ = await foremost()
        })
        await trial("the app hidden", {
            NSApp.hide(nil)
        }, {
            _ = await foremost()
        })

        // Mid-hold of Space.
        check("the window is key again", await foremost())
        await wait(0.5)
        press(49)
        _ = await until(1) { reader.playing }
        await wait(0.5)
        send(.keyDown, 49, " ")
        _ = await until(1) { reader.slowed }
        await wait(0.4)
        other.makeKeyAndOrderFront(nil)
        check("focus lost mid-hold of Space: paused, no half speed left", await until(1) { !reader.playing && !reader.slowed && !model.slowed })
        send(.keyUp, 49, " ")
        other.orderOut(nil)
        _ = await foremost()
        await wait(0.5)
        check("and the key-up that arrives later doesn't resume or pause anything", !reader.playing)

        // Mid-hold of m.
        check("the window is key again", await foremost())
        await wait(0.5)
        press(49)
        _ = await until(1) { reader.playing }
        send(.keyDown, 46, "m")
        _ = await until(1) { model.zoomVisible }
        other.makeKeyAndOrderFront(nil)
        check("focus lost mid-hold of m: zoom closed, paused", await until(1) { !model.zoomVisible && !reader.playing })
        send(.keyUp, 46, "m")
        other.orderOut(nil)
        _ = await foremost()
        await wait(0.6)
        check("and releasing it later doesn't resume", !reader.playing && !model.zoomVisible)

        // The chapter list stays open, paused.
        check("the window is key again", await foremost())
        await wait(0.5)
        press(17, "t")
        _ = await until(1) { model.chapterListVisible }
        other.makeKeyAndOrderFront(nil)
        _ = await until(1) { !window.isKeyWindow }
        check("the chapter list stays open", model.chapterListVisible && !reader.playing)
        other.orderOut(nil)
        _ = await foremost()
        press(53)

        // With nothing playing, losing focus changes nothing.
        let before = reader.index
        other.makeKeyAndOrderFront(nil)
        await wait(0.3)
        check("losing focus while paused moves nothing", reader.index == before && !reader.playing && model.screen == .reader)
        other.close()
        return ok
    }
}
