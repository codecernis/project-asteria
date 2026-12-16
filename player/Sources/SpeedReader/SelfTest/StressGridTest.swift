import AppKit
import PlayerCore

extension SelfTest {
    /// The scroll view behind the cover grid.
    static func gridScroller(_ app: AppDelegate) -> NSScrollView? {
        func walk(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView, scroll.documentView != nil { return scroll }
            for sub in view.subviews { if let found = walk(sub) { return found } }
            return nil
        }
        return app.window.contentView.flatMap(walk)
    }

    /// A real scroll-wheel event over the grid, dispatched through the window's own `sendEvent`
    /// (hit test, scroll view and all). Pixel units, like a trackpad.
    static func wheel(_ pixels: Int, over scroll: NSScrollView, in window: NSWindow) {
        let centre = scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: nil)
        // An event made from a CGEvent carries no window, so its location reads as a screen point (bottom-left
        // origin); aimed at where the view's centre is in the window, `sendEvent` hit-tests the window as for a real one.
        let height = NSScreen.screens.first?.frame.height ?? 0
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(pixels), wheel2: 0, wheel3: 0)
        else { return }
        cg.location = CGPoint(x: centre.x, y: height - centre.y)
        guard let event = NSEvent(cgEvent: cg) else { return }
        if args.contains("--debug") { print("wheel \(event.type.rawValue) win \(event.windowNumber) at \(event.locationInWindow) dy \(event.scrollingDeltaY) precise \(event.hasPreciseScrollingDeltas); view at \(centre)") }
        window.sendEvent(event)
    }

    final class FrameLog: NSObject {
        var stamps: [Double] = []
        var intervals: [Double] = []
        var onFrame: (() -> Void)?
        @objc func frame(_ link: CADisplayLink) {
            stamps.append(link.timestamp)
            intervals.append(link.targetTimestamp - link.timestamp)
            onFrame?()
        }
    }

    /// Scrolls the cover grid from the top to the bottom and back, twice, by scroll-wheel events through the
    /// window, and logs every frame of a display link: how many, the longest gap, how many ran over 1.5 frames.
    /// The first trip finds the covers cold, the second warm.
    static func stressgrid(_ app: AppDelegate) async -> Bool {
        let model = app.model
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        // Scrolling needs no focus, but a window behind others may get no frames, so ask and carry on.
        let front = await foremost(app)
        print("  window in front: \(front)")
        guard let view = app.window.contentView else { return false }
        check("the library is on screen with its books: \(model.books.count)", model.screen == .library && model.books.count >= 50)
        guard let scroll = gridScroller(app), let doc = scroll.documentView else {
            print("no scroll view under the grid")
            return false
        }
        await wait(0.5)
        let log = FrameLog()
        let link = view.displayLink(target: log, selector: #selector(FrameLog.frame))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        let clip = scroll.contentView
        func offset() -> Double { Double(clip.bounds.origin.y) }
        let flipped = doc.isFlipped
        let travel = Double(doc.frame.height - clip.bounds.height)
        check("the grid is taller than the window: \(Int(travel)) px to scroll", travel > 1000)
        // Where the top and the bottom are, whichever way the view is flipped.
        let top = offset()
        let nominal = 1 / Double(NSScreen.main?.maximumFramesPerSecond ?? 60)
        print(String(format: "  display: %@, nominal %.1f ms a frame", NSScreen.main?.localizedName ?? "?", nominal * 1000))
        // About 2 s from end to end, as a quick flick would.
        let step = max(8, Int(travel / (2 / nominal)))
        var worstOverall = 0.0

        func trip(_ name: String, down: Bool) async -> Bool {
            let start = log.stamps.count
            let began = CACurrentMediaTime()
            var sent = 0
            while CACurrentMediaTime() - began < 20 {
                let before = offset()
                // Positive wheel moves the content down the screen, so the view looks up.
                wheel(down ? -step : step, over: scroll, in: app.window)
                sent += 1
                await wait(nominal)
                if abs(offset() - before) < 0.5, sent > 3 {
                    // Not moving: at an end, or the events aren't reaching the view.
                    break
                }
            }
            await wait(0.3)
            let frames = Array(log.stamps[start...])
            let intervals = Array(log.intervals[start...])
            guard frames.count > 10 else {
                print("  \(name): only \(frames.count) frames")
                return false
            }
            let gaps = zip(frames.dropFirst(), frames).map { $0 - $1 }
            // The display's actual refresh interval, from the link itself while it is busy.
            let refresh = intervals.sorted()[intervals.count / 2]
            let long = gaps.filter { $0 > refresh * 1.5 }
            worstOverall = max(worstOverall, gaps.max() ?? 0)
            print(String(
                format: "  %@: %d events, %d frames, refresh %.2f ms, longest gap %.1f ms, %d gaps over 1.5 frames (%.1f ms)",
                name, sent, frames.count, refresh * 1000, (gaps.max() ?? 0) * 1000, long.count, refresh * 1500))
            if !long.isEmpty {
                let at = gaps.enumerated().filter { $0.element > refresh * 1.5 }.prefix(12).map { String(format: "#%d %.0f ms", $0.offset, $0.element * 1000) }
                print("    long gaps: " + at.joined(separator: ", "))
            }
            fflush(stdout)
            return long.isEmpty
        }

        let down = flipped ? 1.0 : -1.0
        _ = down
        for pass in ["cold", "warm"] {
            let decodes = model.covers.decodes
            let a = await trip("\(pass) down", down: true)
            let atBottom = abs(offset() - top) > travel * 0.9
            check("\(pass): the grid went to the bottom (offset \(Int(offset())) of \(Int(travel)))", atBottom)
            let b = await trip("\(pass) back up", down: false)
            check("\(pass): and back to the top (offset \(Int(offset())))", abs(offset() - top) < 2)
            check("\(pass): no dropped frames", a && b)
            print("  \(pass): \(model.covers.decodes - decodes) covers decoded")
        }
        check("longest gap in the whole run \(Int(worstOverall * 1000)) ms", true)
        return ok
    }
}
