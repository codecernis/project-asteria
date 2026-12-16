import AppKit
import PlayerCore

extension SelfTest {
    static func minimap(_ app: AppDelegate) async -> Bool {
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
    static func gapIsClean(_ view: NSView, _ strip: MinimapView) -> Bool {
        guard let image = picture(of: view, detail: 1), let data = image.bitmapData else { return false }
        let left = Int(view.bounds.width - strip.bounds.width) + 1
        func pixel(_ x: Int, _ y: Int) -> [UInt8] {
            let p = data + y * image.bytesPerRow + x * image.samplesPerPixel
            return [p[0], p[1], p[2]]
        }
        let flat = pixel(left, 1)
        return (1..<27).allSatisfy { y in (left..<image.pixelsWide - 1).allSatisfy { pixel($0, y) == flat } }
    }
}
