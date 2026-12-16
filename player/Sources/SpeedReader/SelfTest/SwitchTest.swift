import AppKit
import PlayerCore

extension SelfTest {
    /// `l` and `h` into the book's longest chapter, with nothing loaded ahead,
    /// from key press to everything drawn.
    static func chapterSwitch(_ app: AppDelegate) async -> Bool {
        let model = app.model
        guard openBook(model), let reader = model.reader, let window = app.window else { return false }
        if !model.minimapVisible { model.toggleMinimap() }
        let chapters = reader.book.chapters
        let longest = chapters.indices.dropFirst().dropLast().max { chapters[$0].words < chapters[$1].words }!
        var ok = true
        for (name, key, from) in [("l", Key.nextChapter, longest - 1), ("h", .previousChapter, longest + 1)] {
            var times: [Double] = []
            for _ in 0..<10 {
                reader.jumpChapter(by: from - reader.chapterIndex, 0)
                _ = model.keyDown(.up, isRepeat: true)  // so the app has caught up with where the reader is
                await wait(0.3)  // let any loading ahead finish, then throw it away
                model.forgetChaptersForTest()
                let draws = model.minimapView.chapterDraws
                let began = CACurrentMediaTime()
                _ = model.keyDown(key, isRepeat: false)
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                CATransaction.flush()
                times.append((CACurrentMediaTime() - began) * 1000)
                ok = ok && reader.chapterIndex == longest && model.wordView.token == reader.chapter.tokens[0]
                    && model.minimapView.chapterDraws == draws + 1 && model.minimapView.current == 0
            }
            print(String(
                format: "%@ into \"%@\" (%d words), nothing loaded ahead: %.1f ms typical, %.1f ms worst of 10",
                name, chapters[longest].title, chapters[longest].words, times.sorted()[5], times.max()!))
            ok = ok && times.max()! < 100
        }
        return ok
    }
}
