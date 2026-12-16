import AppKit
import PlayerCore

extension SelfTest {
    /// The chapter list on a long book: opening, typing, filtering, picking, closing.
    static func chapters(_ app: AppDelegate) async -> Bool {
        let model = app.model
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        guard openBook(model), let reader = model.reader, let window = app.window, let content = window.contentView else { return false }
        _ = await foremost(app)
        let titles = reader.book.chapters.map(\.title)
        print("  \(reader.book.title): \(titles.count) chapters")
        let editing = { (window.firstResponder as? NSText)?.isFieldEditor == true }
        let home = min(40, titles.count / 2)
        reader.go(toChapter: home)
        model.refresh()
        reader.jump(to: 30)
        press(49)
        check("playing before the list opens", await until(1) { reader.playing })

        press(17, "t")
        check("t opens the list and pauses", await until(1) { model.chapterListVisible && !reader.playing })
        check("every chapter is listed", model.chapterMatches.count == titles.count)
        check("the current chapter is the picked row", model.chapterSelected == home)
        check("the search field has focus", await until(1.5) { editing() })
        let (place, chapter, wpm) = (reader.index, reader.chapterIndex, reader.wpm)

        // Letters go to the field, never the reader: h, l, j, k, m, space, [ ].
        type("hljkm[] ")
        check("typing fills the field", await until(1) { model.chapterQuery == "hljkm[] " })
        await wait(0.2)
        check("and moves nothing in the book", reader.chapterIndex == chapter && reader.index == place && !reader.playing)
        check("no zoom, no map toggle", !model.zoomVisible && model.minimapVisible)
        for _ in 0..<8 { press(51) }
        check("delete empties it", await until(1) { model.chapterQuery.isEmpty } && model.chapterMatches.count == titles.count)
        press(123)
        press(124)
        await wait(0.1)
        check("← and → are the field's, not speed or sentence", reader.wpm == wpm && reader.index == place)

        // A number, a word, and nothing.
        type("12")
        let number = ChapterFilter.matches("12", in: titles)
        check(
            "a number filters (\(number.count) rows)",
            await until(1) { model.chapterQuery == "12" } && model.chapterMatches == number && !number.isEmpty)
        check("the best match is picked", model.chapterSelected == 0)
        press(51)
        press(51)
        let word = String(titles[min(home + 3, titles.count - 1)].split(separator: " ").last ?? "the").lowercased()
        type(word)
        let words = ChapterFilter.matches(word, in: titles)
        check(
            "a word filters (\(word): \(words.count) rows)",
            await until(1) { model.chapterQuery == word } && model.chapterMatches == words && !words.isEmpty)
        for _ in 0..<word.count { press(51) }
        type("zzqqxx")
        check("no match gives an empty list", await until(1) { model.chapterMatches.isEmpty })
        press(36)
        await wait(0.2)
        check("↵ with nothing found goes nowhere", model.chapterListVisible && reader.chapterIndex == chapter)
        for _ in 0..<6 { press(51) }
        _ = await until(1) { model.chapterQuery.isEmpty }

        // ↑ and ↓ move; ↵ goes and stays paused.
        type("1")
        let ones = ChapterFilter.matches("1", in: titles)
        _ = await until(1) { model.chapterMatches == ones }
        press(125)
        press(125)
        press(126)
        check("↓ ↓ ↑ picks the second row", await until(1) { model.chapterSelected == 1 })
        press(126)
        press(126)
        check("↑ stops at the first row", await until(1) { model.chapterSelected == 0 })
        press(125)
        press(36)
        check("↵ goes to the picked chapter, paused", await until(1) { reader.chapterIndex == ones[1] && !model.chapterListVisible })
        check("at its first word", reader.index == 0 && !reader.playing)
        check("and shows it", model.chapterTitle == titles[ones[1]])
        check("the place was saved", model.library.loadProgress().places[reader.book.id]?.position == reader.position)

        // Esc closes and leaves the place.
        let now = (reader.chapterIndex, reader.index)
        press(17, "t")
        check("t opens it again", await until(1) { model.chapterListVisible && editing() })
        check("with an empty field and the current chapter picked", model.chapterQuery.isEmpty && model.chapterSelected == reader.chapterIndex)
        press(53)
        check("Esc closes it and the book stays open", await until(1) { !model.chapterListVisible } && model.screen == .reader)
        check("nowhere else", (reader.chapterIndex, reader.index) == now)
        await wait(0.2)
        check("the field is gone, so keys reach the reader again", !editing())
        press(37, "l")
        check("l now changes chapter", await until(1) { reader.chapterIndex == now.0 + 1 })
        reader.go(toChapter: now.0)

        // t in an empty field closes it; t in a typed query is a letter.
        press(17, "t")
        _ = await until(1) { model.chapterListVisible && editing() }
        press(17, "t")
        check("t in an empty field closes it", await until(1) { !model.chapterListVisible })
        press(17, "t")
        _ = await until(1) { model.chapterListVisible && editing() }
        type("xt")
        check("t after other text is typed", await until(1) { model.chapterQuery == "xt" } && model.chapterListVisible)
        press(51)
        press(51)
        _ = await until(1) { model.chapterQuery.isEmpty }

        // A click on a row. The list is 70% of the window, centred; rows start below the field.
        type("situation")
        let found = ChapterFilter.matches("situation", in: titles)
        _ = await until(1) { model.chapterMatches == found }
        await wait(0.3)
        if found.count > 2 {
            let (w, h) = (content.bounds.width, content.bounds.height)
            let top = h * 0.15 + ChapterList.headerHeight + 1 + 6
            let y = top + ChapterList.rowHeight * 2.5
            _ = await foremost(app)
            await click(content, at: CGPoint(x: w / 2, y: content.isFlipped ? y : h - y))
            check("a click on the third row goes there", await until(1) { reader.chapterIndex == found[2] && !model.chapterListVisible })
            if !ok { print("      key \(window.isKeyWindow), active \(NSApp.isActive), at \(reader.chapterIndex), wanted \(found[2])") }
        } else {
            check("enough rows to click one (\(found.count))", false)
        }

        // On a status window it works the same: that book has them.
        press(53)
        guard let omni = model.books.first(where: { $0.id.hasPrefix("omniscient-readers-viewpoint-main") }) else { return false }
        model.open(omni)
        if let reader = model.reader, let (card, first) = firstCard(model, reader) {
            reader.go(toChapter: card)
            reader.jump(to: first)
            model.refresh()
            check("on a status window", model.token?.tag == .card)
            press(49)
            _ = await until(1) { reader.playing }
            press(17, "t")
            check("t opens the list and pauses there too", await until(1) { model.chapterListVisible && !reader.playing && reader.token.tag == .card })
            press(53)
            _ = await until(1) { !model.chapterListVisible }
            check("Esc leaves the card as it was", reader.index == first && model.token?.tag == .card)
        }
        return ok
    }
}
