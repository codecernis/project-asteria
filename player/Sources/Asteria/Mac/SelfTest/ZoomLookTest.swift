import AppKit
import PlayerCore

extension SelfTest {
    /// A ZoomView at 620x430 over the reader: stills at a chapter's start, middle
    /// and end and on a card, for checking by eye, and the time `show` takes.
    static func zoomlook(_ app: AppDelegate) async -> Bool {
        let model = app.model
        guard let dir = value("--out").map({ URL(filePath: $0) }), let content = app.window.contentView,
            let recorder = try? Recorder(view: content, to: dir.appending(path: "unused.mp4")),
            openBook(model), let reader = model.reader
        else { return false }
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        // The longest chapter, and the one with the biggest card.
        var longest = (0, 0)
        var biggest = (0, 0, 0)  // length, chapter, token
        for c in 0..<reader.book.chapters.count {
            guard let tokens = try? model.library.chapter(c, of: reader.book).tokens else { continue }
            if tokens.count > longest.0 { longest = (tokens.count, c) }
            for (t, token) in tokens.enumerated() where token.tag == .card && token.text.count > biggest.0 {
                biggest = (token.text.count, c, t)
            }
        }
        let zoom = ZoomView(frame: NSRect(x: 0, y: 0, width: 620, height: 430))
        zoom.frame.origin = CGPoint(
            x: ((content.bounds.width - 620) / 2).rounded(), y: ((content.bounds.height - 430) / 2).rounded())
        content.addSubview(zoom)

        func still(_ name: String, chapter c: Int, token: (Chapter) -> Int) async {
            guard let chapter = try? model.library.chapter(c, of: reader.book) else { return }
            let began = CACurrentMediaTime()
            zoom.show(chapter, current: token(chapter))
            let ms = (CACurrentMediaTime() - began) * 1000
            print(String(format: "  %@: chapter %d, %d tokens, show %.1f ms, offset %.0f of %.0f", name, c, chapter.tokens.count, ms, zoom.offset, zoom.layout?.height ?? 0))
            if name == "start" { check("show on the longest chapter under 50 ms", ms < 50) }
            await wait(0.4)
            recorder.still(dir.appending(path: "zoom-\(name).png"))
        }
        await still("start", chapter: longest.1) { _ in 0 }
        await still("middle", chapter: longest.1) { $0.tokens.count / 2 }
        await still("end", chapter: longest.1) { $0.tokens.count - 1 }
        if biggest.0 > 0 {
            await still("card", chapter: biggest.1) { _ in biggest.2 }
            // A word further on, then back: the mark follows without scrolling.
            let before = zoom.offset
            zoom.current = biggest.2 + 1
            await wait(0.2)
            check("current moves the mark, not the scroll", zoom.offset == before)
            recorder.still(dir.appending(path: "zoom-card-next.png"))
        }

        // A click on a word names it.
        if let chapter = try? model.library.chapter(longest.1, of: reader.book) {
            zoom.show(chapter, current: chapter.tokens.count / 2)
            let mark = zoom.current
            var picked = -1
            zoom.onPick = { picked = $0 }
            if let rect = zoom.markRects.first {
                let event = NSEvent.mouseEvent(
                    with: .leftMouseDown, location: zoom.convert(CGPoint(x: rect.midX, y: rect.midY), to: nil),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: zoom.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                zoom.mouseDown(with: event)
            }
            check("a click on the marked word picks it", picked == mark)
        }

        // Moving `current` repaints dirtyRect(for:) of the old and new word only: every
        // pixel that differs between two full draws must lie inside those.
        func bitmap() -> NSBitmapImageRep? {
            guard let rep = zoom.bitmapImageRepForCachingDisplay(in: zoom.bounds) else { return nil }
            zoom.cacheDisplay(in: zoom.bounds, to: rep)
            return rep
        }
        func changed(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> CGRect {
            var box = CGRect.null
            let scale = CGFloat(a.pixelsWide) / zoom.bounds.width
            for y in 0..<a.pixelsHigh {
                for x in 0..<a.pixelsWide where a.colorAt(x: x, y: y) != b.colorAt(x: x, y: y) {
                    box = box.union(CGRect(x: CGFloat(x) / scale, y: CGFloat(y) / scale, width: 1 / scale, height: 1 / scale))
                }
            }
            return box
        }
        for (name, c, from, to) in [("a word", longest.1, 100, 101), ("next paragraph", longest.1, 100, 160), ("far", longest.1, 100, 900)] {
            guard let chapter = try? model.library.chapter(c, of: reader.book) else { continue }
            zoom.show(chapter, current: from)
            guard let before = bitmap() else { continue }
            let old = zoom.dirtyRect(for: from)
            zoom.current = to
            guard let after = bitmap() else { continue }
            let box = changed(before, after)
            let repaint = old.union(zoom.dirtyRect(for: to))
            check("repaint covers every changed pixel (\(name): \(box) in \(repaint))", box.isNull || repaint.contains(box))
        }
        zoom.removeFromSuperview()
        return ok
    }
}
