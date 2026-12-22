import AppKit
import PlayerCore

extension SelfTest {
    /// A run of the same word blinks between each, on screen and not only in the reader. Then a long break and a short one.
    static func blink(_ app: AppDelegate) async -> Bool {
        let model = app.model
        guard openBook(model), let reader = model.reader else { return false }
        guard let (chapter, from, count) = longestRun(model) else {
            print("no repeated words in this book")
            return false
        }
        reader.go(toChapter: chapter)
        reader.jump(to: from)
        reader.rampEnabled = false
        model.refresh()
        await wait(0.5)
        let view = model.wordView
        var blinks: [Double] = []
        var began: Double?
        var drawn = true
        var changes = 0
        model.onAdvance = { _ in if reader.index > from, reader.index < from + count { changes += 1 } }
        press(49)
        _ = await until(2) { reader.playing }
        _ = await until(20) {
            if view.blank, began == nil {
                began = CACurrentMediaTime()
                // Nothing red is drawn while the word is out.
                drawn = drawn && picture(of: view, detail: 1).map { redCentre($0) == nil } == true
            } else if !view.blank, let start = began {
                blinks.append(CACurrentMediaTime() - start)
                began = nil
                drawn = drawn && picture(of: view, detail: 1).flatMap(redCentre) != nil
            }
            return reader.index >= from + count
        }
        model.onAdvance = nil
        let ms = blinks.map { Int(($0 * 1000).rounded()) }
        print("\(count) times the same word in a row: \(changes) changes, \(blinks.count) blinks of \(ms) ms, drawn right: \(drawn)")
        var ok = changes == count - 1 && blinks.count == count - 1 && drawn && blinks.allSatisfy { $0 > 0.02 && $0 < 0.12 }

        // Stop well into a sentence, wait, and play.
        for (pause, back) in [(1.0, false), (Reader.breakSeconds + 1, true)] {
            if !reader.playing { press(49) }
            _ = await until(30) { into(reader) >= 5 }
            press(49)
            _ = await until(2) { !reader.playing }
            await wait(0.3)
            let stopped = reader.index
            let start = stopped - into(reader)
            await wait(pause)
            let shown = reader.index
            press(49)
            _ = await until(2) { reader.playing }
            let now = reader.index
            print("stopped \(stopped - start) words into a sentence for \(Int(pause)) s: carried on \(now - start) words in")
            ok = ok && shown == stopped && (back ? now <= start + 1 : now >= stopped)
        }
        press(49)
        _ = await until(2) { !reader.playing }
        return ok
    }

    private static func into(_ reader: Reader) -> Int {
        let tokens = reader.chapter.tokens
        guard ![.pause, .card].contains(reader.token.tag) else { return 0 }
        return reader.index - (tokens.firstIndex { $0.sentence == reader.token.sentence && $0.tag != .pause } ?? reader.index)
    }

    /// Chapter, first token and length of the longest run of one word with a red letter in it.
    private static func longestRun(_ model: AppModel) -> (Int, Int, Int)? {
        guard let book = model.reader?.book else { return nil }
        var best: (Int, Int, Int)?
        for c in book.chapters.indices {
            guard let tokens = (try? model.library.chapter(c, of: book))?.tokens else { continue }
            var i = 0
            while i < tokens.count {
                var end = i + 1
                while end < tokens.count, tokens[end].text == tokens[i].text, tokens[end].tag == tokens[i].tag { end += 1 }
                if end - i > max(best?.2 ?? 2, 2), ![.pause, .card].contains(tokens[i].tag), tokens[i].text.contains(where: \.isLetter), tokens.count > end + 40 { best = (c, i, end - i) }
                i = end
            }
        }
        return best
    }
}
