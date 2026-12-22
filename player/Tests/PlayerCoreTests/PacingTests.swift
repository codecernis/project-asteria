import Foundation
import Testing

@testable import PlayerCore

/// A chapter from tokens as the importer writes them, one paragraph.
private func one(_ tokens: [Token]) -> Chapter {
    Chapter(title: "C", paragraphs: [Paragraph(start: 0, hash: "h")], tokens: tokens)
}

/// Runs the clock until something stops it or the time is up. Returns when it ended.
@discardableResult
private func run(_ r: Reader, from: Double, for seconds: Double, until done: () -> Bool = { false }) -> Double {
    var now = from
    while now < from + seconds, r.playing, !done() {
        now += 1 / 60
        r.tick(now, frame: 1 / 60)
    }
    return now
}

private let words = (0..<40).map { "one two three | four five \($0)" }

// MARK: Pauses

@Test func normalPacingChangesNoWord() {
    let c = one([Token(text: "Remarkable,", weight: 2.25), Token(text: "end.", weight: 2.8), Token(text: "", tag: .pause, weight: 6)])
    #expect(c.paced(Pacing()).tokens == c.tokens)
}

@Test func pausesStretchAndShrinkButPlainWordsDont() {
    // Ten letters is 1.5 for length, and a comma 1.5 on top.
    let c = one([Token(text: "Remarkable,", weight: 2.25), Token(text: "Remarkable", weight: 1.5), Token(text: "end.", weight: 2.8)])
    let long = c.paced(Pacing(pauses: .long)).tokens.map(\.weight)
    let short = c.paced(Pacing(pauses: .short)).tokens.map(\.weight)
    for (got, want) in zip(long, [1.5 * 1.75, 1.5, 3.7]) { #expect(abs(got - want) < 1e-9) }
    for (got, want) in zip(short, [1.5 * 1.25, 1.5, 1.9]) { #expect(abs(got - want) < 1e-9) }
}

@Test func aWordNeverGetsLessThanItsPlainTime() {
    // Glitch text can weigh less than its letters say.
    let c = one([Token(text: "Remarkable", weight: 1.0)])
    for pauses in Pacing.Pauses.allCases { #expect(c.paced(Pacing(pauses: pauses)).tokens[0].weight == 1) }
}

@Test func statusWindowsStayUpLongerOrShorter() {
    let c = one([Token(text: "[Status]", tag: .card, weight: 20)])
    #expect(c.paced(Pacing(cards: .longer)).tokens[0].weight == 30)
    #expect(abs(c.paced(Pacing(cards: .shorter)).tokens[0].weight - 14) < 1e-9)
    #expect(c.paced(Pacing(cards: .wait)).tokens[0].weight == 20)
}

@Test func aSceneBreakIsLongEnoughToNotice() {
    let c = one([Token(text: "a"), Token(text: "", tag: .pause, weight: 2), Token(text: "b"), Token(text: "", tag: .pause, weight: 6)])
    let got = c.paced(Pacing()).tokens.map(\.weight)
    #expect(got == [1, 5, 1, 6])
}

@Test func pacingAppliesToTheOpenBookAndToTimeLeft() {
    let c = one([Token(text: "a,", weight: 1.5), Token(text: "b,", weight: 1.5), Token(text: "c", weight: 1)])
    let r = reader([c, c], wpm: 120)
    #expect(abs(r.secondsLeftInChapter - 2) < 1e-9)
    r.pacing = Pacing(pauses: .long)
    #expect(abs(r.secondsLeftInChapter - 2.25) < 1e-9)
    r.go(toChapter: 1)
    #expect(abs(r.secondsLeftInChapter - 2.25) < 1e-9)
    r.pacing = Pacing()
    #expect(abs(r.secondsLeftInChapter - 2) < 1e-9)
}

// MARK: Status windows

@Test func aStatusWindowCanWaitForSpace() {
    let r = reader([chapter("C", ["[Status]", "after the card"], cards: [0])])
    r.pacing = Pacing(cards: .wait)
    r.play(0)
    run(r, from: 0, for: 60)
    #expect(r.index == 0 && r.playing && r.waiting)
    #expect(r.cardRemaining(at: 60).fraction == 1)
    r.spaceDown(60.1)
    r.spaceUp(60.2)
    #expect(r.index == 1 && r.playing && !r.waiting)
}

@Test func aLongPressOnAWaitingWindowKeepsIt() {
    let r = reader([chapter("C", ["[Status]", "after the card"], cards: [0])])
    r.pacing = Pacing(cards: .wait)
    r.play(0)
    r.spaceDown(1)
    r.spaceUp(3)
    run(r, from: 3, for: 20)
    #expect(r.index == 0 && r.waiting)
}

@Test func wordsStartSlowlyAfterAStatusWindow() {
    let r = reader([chapter("C", ["one two three four five six", "[Status]", "after the card"], cards: [1])])
    r.play(0)
    let shown = run(r, from: 0, for: 60) { r.token.text == "after" }
    #expect(r.ramp(at: shown) > 1.5)
}

// MARK: Stopping

@Test func readingCanStopBetweenChapters() {
    let r = reader([chapter("A", ["one two"]), chapter("B", ["three four"])])
    r.stopsAtChapterEnd = true
    r.play(0)
    let end = run(r, from: 0, for: 60)
    #expect(!r.playing && r.chapterIndex == 1 && r.index == 0)
    #expect(r.stop == .chapterEnd)
    r.play(end + 60)
    #expect(r.playing && r.stop == nil)
}

@Test func aPlainPauseIsNoStop() {
    let r = reader([long])
    r.play(0)
    r.tick(0.1)
    r.pause()
    #expect(r.stop == nil)
}

@Test func noKeyForALongTimeStopsAtTheChapterEnd() {
    let r = reader([chapter("A", words), chapter("B", words), chapter("C", words)])
    r.idleSeconds = 30
    r.touched(0)
    r.play(0)
    let end = run(r, from: 0, for: 600)
    #expect(!r.playing && r.stop == .idle && r.index == 0)
    #expect(r.chapterIndex == 1, "chapter A alone lasts over 30 s")
    // And there's a way back to the last place someone was there.
    #expect(r.canGoBack)
    r.goBack()
    #expect(r.chapterIndex == 0 && r.index == 0 && !r.playing)
    #expect(end > 30)
}

@Test func noddingOffAfterAChapterJumpGoesBackToTheNewChapter() {
    let r = reader([chapter("A", words), chapter("B", words), chapter("C", words)])
    r.idleSeconds = 30
    r.play(0)
    // The key that jumps is the last one pressed.
    r.touched(1)
    r.jumpChapter(by: 1, 1)
    run(r, from: 1, for: 600)
    #expect(r.stop == .idle && r.chapterIndex == 2)
    r.goBack()
    #expect(r.chapterIndex == 1 && r.index == 0, "not the chapter you left")
}

@Test func aKeyPressStartsTheNodOffClockAgain() {
    let r = reader([chapter("A", words), chapter("B", words)])
    r.idleSeconds = 60
    r.touched(0)
    r.play(0)
    run(r, from: 0, for: 600) {
        // Someone's there all along.
        r.touched(Double(r.index))
        return r.chapterIndex == 1
    }
    #expect(r.playing && r.chapterIndex == 1)
}

// MARK: The way back

@Test func aStrayChapterJumpCanBeUndoneToTheWord() {
    let r = reader([chapter("A", words), chapter("B", words), chapter("C", words)])
    #expect(!r.canGoBack)
    r.jump(to: 37)
    r.play(0)
    r.pause()
    let at = r.index
    r.jumpChapter(by: 1, 1)
    r.jumpChapter(by: 1, 2)
    #expect(r.chapterIndex == 2 && r.canGoBack)
    r.goBack()
    #expect(r.chapterIndex == 0 && r.index == at && !r.playing)
    // Once more returns to where you'd gone.
    r.goBack()
    #expect(r.chapterIndex == 2 && r.index == 0)
}

@Test func theWayBackIsToWhereYouLastRead() {
    let r = reader([chapter("A", words), chapter("B", words)])
    r.jump(to: 20)
    r.play(0)
    r.pause()
    r.go(toChapter: 1)
    r.jump(to: 50)
    r.jump(to: 60)
    r.goBack()
    #expect(r.chapterIndex == 0 && r.index == 20)
}

@Test func aJumpWhileReadingCanBeUndoneToo() {
    let r = reader([chapter("A", words), chapter("B", words)])
    r.play(0)
    let now = run(r, from: 0, for: 5)
    let at = r.index
    r.jumpChapter(by: 1, now)
    r.goBack()
    #expect(r.chapterIndex == 0 && r.index == at && !r.playing)
}

// MARK: The whole book

@Test func timeLeftInTheBookAddsTheChaptersToCome() {
    let c = one([Token(text: "a"), Token(text: "b"), Token(text: "c")])
    let r = reader([c, c, c], wpm: 120)
    #expect(abs(r.secondsLeftInBook - 4.5) < 1e-9)
    r.go(toChapter: 2)
    #expect(abs(r.secondsLeftInBook - 1.5) < 1e-9)
}
