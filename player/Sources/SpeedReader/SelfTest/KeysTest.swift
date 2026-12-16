import AppKit
import PlayerCore

extension SelfTest {
    static func keys(_ model: AppModel) async -> Bool {
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        guard openBook(model), let reader = model.reader else { return false }
        reader.jumpChapter(by: -reader.chapterIndex, 0)

        press(49)
        check("Space plays", await until(1) { reader.playing })
        check("the screen is kept awake while reading", model.keepingAwake)
        await wait(6)
        press(49)
        check("Space pauses", await until(1) { !reader.playing })
        check("pausing shows the paragraph", model.peek != nil)
        check("the screen may sleep again when paused", !model.keepingAwake)

        // Speed is ← and →; ↑ and ↓ are the text size now, and don't touch the speed.
        let start = reader.wpm
        press(124)
        check("→ is +25 wpm", await until(1) { reader.wpm == start + 25 })
        press(123)
        press(123)
        check("← is -25 wpm", await until(1) { reader.wpm == start - 25 })
        press(124)
        let (scale, at) = (model.settings.textScale, reader.index)
        press(126)
        check("↑ is bigger text, not speed", await until(1) { model.settings.textScale > scale } && reader.wpm == start)
        press(125)
        press(125)
        check("↓ is smaller text, not speed", await until(1) { model.settings.textScale < scale } && reader.wpm == start)
        press(126)
        check("← and the arrows move no word", reader.index == at)

        // Sentences: [ goes back, ] skips ahead.
        let sentence = reader.token.sentence
        press(30, "]")
        check("] skips to the next sentence", await until(1) { reader.token.sentence > sentence } && !reader.playing)
        let ahead = reader.index
        press(33, "[")
        check("[ goes back a sentence", await until(1) { reader.index < ahead })

        // Chapters: h and l, with and without Shift.
        for (prev, next) in [("h", "l"), ("H", "L")] {
            press(37, next)
            check("\(next) goes to the next chapter", await until(1) { reader.chapterIndex == 1 && reader.index == 0 })
            press(4, prev)
            check("\(prev) goes to the previous chapter", await until(1) { reader.chapterIndex == 0 && reader.index == 0 })
        }

        // Words: the one before or after, skipping blank pauses.
        func neighbour(_ i: Int, _ d: Int) -> Int {
            var at = i + d
            while reader.chapter.tokens.indices.contains(at), reader.chapter.tokens[at].tag == .pause { at += d }
            return at
        }
        reader.jump(to: 40)
        for (back, forward) in [("j", "k"), ("J", "K")] {
            let here = reader.index
            press(40, forward)
            check("\(forward) steps one word forward", await until(1) { reader.index == neighbour(here, 1) } && !reader.playing)
            press(38, back)
            check("\(back) steps one word back", await until(1) { reader.index == here } && !reader.playing)
        }
        for (code, key, d) in [(40, "k", 1), (38, "j", -1)] {
            press(49)
            _ = await until(1) { reader.playing }
            let here = reader.index
            press(UInt16(code), key)
            check("\(key) while playing pauses and steps one word", await until(1) { !reader.playing } && reader.index == neighbour(here, d))
        }

        // Edges, started in chapter 1 so a stray chapter jump would show.
        reader.jumpChapter(by: 1, 0)
        reader.jump(to: 0)
        let (firstWord, last) = (reader.index, { reader.jump(to: .max); defer { reader.jump(to: 0) }; return reader.index }())
        press(38, "j")
        await wait(0.15)
        check("j at the first word does nothing", reader.chapterIndex == 1 && reader.index == firstWord)
        reader.jump(to: .max)
        check("the last word is not the closing pause", reader.index == last && reader.token.tag != .pause)
        press(40, "k")
        await wait(0.15)
        check("k at the last word does nothing", reader.chapterIndex == 1 && reader.index == last)

        check("the map starts visible", model.minimapVisible)
        press(46, "m")
        check("m hides the map", await until(1) { !model.minimapVisible })
        press(46, "M")
        check("M shows it again", await until(1) { model.minimapVisible })

        // Cards: find the first in the book and arrive at it by reading.
        guard let (chapter, first) = firstCard(model, reader) else {
            check("book has a status window", false)
            return false
        }
        reader.jumpChapter(by: chapter - reader.chapterIndex, 0)
        reader.jump(to: first - 1)
        let before = reader.index
        check("the word before the status window is a word", before < first && reader.token.tag != .card)
        press(40, "k")
        check("k onto the status window shows it paused", await until(1) { reader.index == first } && reader.token.tag == .card && !reader.playing && model.token?.tag == .card)
        press(40, "k")
        check("k again moves past it", await until(1) { reader.index > first } && reader.token.tag != .card)
        func arrive() async -> Bool {
            if reader.playing { press(49) }
            _ = await until(2) { !reader.playing }
            reader.jumpChapter(by: chapter - reader.chapterIndex, 0)
            if reader.index > first { reader.jumpChapter(by: 0, 0) }
            while reader.index < first - 3 { reader.skipForTest() }
            press(49)
            return await until(8) { reader.token.tag == .card && reader.index == first }
        }
        check("status window shows as a card", await arrive() && model.token?.tag == .card)
        let due = reader.token.weight * 60 / Double(reader.wpm)
        let began = CACurrentMediaTime()
        let moved = await until(due + 2) { reader.index != first }
        let took = CACurrentMediaTime() - began
        check(String(format: "card moves on by itself (%.2f s, formula %.2f s)", took, due), moved && abs(took - due) < 0.1)

        check("back at the card", await arrive())
        await wait(0.5)
        press(49)
        check("tapping Space skips the card", await until(0.4) { reader.index != first } && reader.playing)

        check("back at the card", await arrive())
        press(49, up: false)
        await wait(due + 1.5)
        check("holding Space keeps the card open", reader.index == first && model.holding)
        send(.keyUp, 49, "")
        check("letting go lets it finish", await until(due + 1) { reader.index != first })

        press(53)
        check("Esc returns to the library", await until(1) { model.screen == .library })
        check("with the book just read selected", model.books[model.selected].id == reader.book.id)
        return ok
    }

    static func firstCard(_ model: AppModel, _ reader: Reader) -> (chapter: Int, token: Int)? {
        for c in 0..<min(40, reader.book.chapters.count) {
            if let t = try? model.library.chapter(c, of: reader.book).tokens.firstIndex(where: { $0.tag == .card }), t > 3 {
                return (c, t)
            }
        }
        return nil
    }
}
