import AppKit
import PlayerCore

extension SelfTest {
    /// Stills of the hardest things to fit: the biggest card, the longest
    /// word, a system message. For checking by eye.
    static func looks(_ app: AppDelegate) async -> Bool {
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
}
