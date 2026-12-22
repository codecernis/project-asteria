import Foundation
import Testing

@testable import PlayerCore

/// Build a chapter from paragraphs of words. "|" starts a new sentence.
func chapter(_ title: String, _ paras: [String], cards: Set<Int> = []) -> Chapter {
    var tokens: [Token] = []
    var starts: [Paragraph] = []
    var sentence = 0
    for (p, text) in paras.enumerated() {
        starts.append(Paragraph(start: tokens.count, hash: String(text.lowercased().filter { $0.isLetter }.hashValue)))
        if cards.contains(p) {
            tokens.append(Token(text: text, tag: .card, weight: 10, sentence: sentence, paragraph: p))
        } else {
            for (i, part) in text.split(separator: "|").enumerated() {
                if i > 0 { sentence += 1 }
                for word in part.split(separator: " ") {
                    let weight = [1.0, 1.3, 2.2, 1.5][tokens.count % 4]
                    tokens.append(Token(text: String(word), weight: weight, sentence: sentence, paragraph: p))
                }
            }
        }
        sentence += 1
    }
    tokens.append(Token(text: "", tag: .pause, weight: 6, sentence: sentence, paragraph: paras.count - 1))
    return Chapter(title: title, paragraphs: starts, tokens: tokens)
}

func reader(_ chapters: [Chapter], at position: Position? = nil, wpm: Int = 300) -> Reader {
    Reader(book: info(chapters), at: position, wpm: wpm) { chapters.indices.contains($0) ? chapters[$0] : nil }!
}

func info(_ chapters: [Chapter]) -> BookInfo {
    BookInfo(id: "b", title: "B", author: "A", chapters: chapters.map {
        .init(title: $0.title, words: $0.tokens.count, weight: $0.tokens.reduce(0) { $0 + $1.weight })
    })
}

let long = chapter("Long", (0..<400).map { "word number \($0) goes here | and then on" })

@Test(arguments: [300, 600], [60.0, 120.0, 59.94])
func twoMinutesDoNotDrift(wpm: Int, hz: Double) {
    let r = reader([long], wpm: wpm)
    r.play(0)
    // Skip the ramp so the plain formula applies.
    var now = 0.0
    while now < Reader.rampSeconds + 1 {
        now += 1 / hz
        r.tick(now, frame: 1 / hz)
    }
    while !r.tick(now, frame: 1 / hz) { now += 1 / hz }
    let (began, from) = (now, r.index)
    var worst = 0.0
    var expected = 0.0
    while now - began < 120 {
        now += 1 / hz
        let before = r.index
        if r.tick(now, frame: 1 / hz) {
            #expect(r.index == before + 1, "a word was skipped")
            expected += long.tokens[before].weight * 60 / Double(wpm)
            worst = max(worst, abs(now - began - expected))
        }
    }
    let measured = now - began
    #expect(r.index - from > 200)
    #expect(worst < 1.01 / hz + 1e-6, "every word lands within a frame of the formula, not just the last")
    #expect(abs(measured - expected) / measured < 0.01)
}

@Test func aStallDoesNotRaceThroughWords() {
    let r = reader([long])
    r.play(0)
    r.tick(0.1)
    let before = r.index
    r.tick(3600)
    #expect(r.index == before + 1)
    r.tick(3600.01)
    #expect(r.index == before + 1)
}

@Test func rampStartsSlowAndEndsAtFullSpeed() {
    let r = reader([long])
    r.play(10)
    #expect(abs(r.ramp(at: 10) - 1.6) < 1e-9)
    #expect(r.ramp(at: 11) < 1.6 && r.ramp(at: 11) > 1)
    #expect(r.ramp(at: 12) == 1 && r.ramp(at: 50) == 1)
    #expect(abs(r.deadline - (10 + 0.2 * 1.6)) < 1e-9)
}

@Test func spaceTogglesAndSpeedSteps() {
    let r = reader([long])
    r.spaceDown(0)
    r.spaceUp(0.1)
    #expect(r.playing)
    r.changeSpeed(by: Reader.step, 0.1)
    #expect(r.wpm == 325)
    r.spaceDown(1)
    r.spaceUp(1.1)
    #expect(!r.playing)
    r.changeSpeed(by: -5000, 1)
    #expect(r.wpm == 100)
    r.changeSpeed(by: 5000, 1)
    #expect(r.wpm == 1000)
}

@Test func speedChangeRescalesTheWordOnScreen() {
    let r = reader([long], wpm: 300)
    r.play(0)
    let left = r.deadline - 0.1
    r.changeSpeed(by: 300, 0.1)
    #expect(abs(r.deadline - 0.1 - left / 2) < 1e-9)
}

@Test func rewindGoesToSentenceStartThenBack() {
    let c0 = chapter("Zero", ["first one here now", "last line of zero | final words"])
    let c1 = chapter("One", ["alpha beta gamma delta epsilon | zeta eta theta iota kappa"])
    let r = reader([c0, c1], at: Position(chapter: 1, in: c1, token: 9))
    r.rewind(0)
    #expect(r.token.text == "zeta")
    r.rewind(0)
    #expect(r.token.text == "alpha")
    r.rewind(0)
    #expect((r.chapterIndex, r.token.text) == (0, "final"))
    for _ in 0..<5 { r.rewind(0) }
    #expect((r.chapterIndex, r.index) == (0, 0))
}

@Test func chaptersJumpAndClamp() {
    let chapters = [chapter("A", ["a a a"]), chapter("B", ["b b b"])]
    let r = reader(chapters)
    r.jumpChapter(by: 1, 0)
    #expect((r.chapterIndex, r.index) == (1, 0))
    r.jumpChapter(by: 1, 0)
    #expect(r.chapterIndex == 1)
    r.jumpChapter(by: -1, 0)
    r.jumpChapter(by: -1, 0)
    #expect((r.chapterIndex, r.index) == (0, 0))
}

@Test func readsOnIntoTheNextChapterAndStopsAtTheEnd() {
    let r = reader([chapter("A", ["a a"]), chapter("B", ["b b"])])
    r.play(0)
    var now = 0.0
    while r.playing, now < 60 {
        now += 1 / 60
        r.tick(now, frame: 1 / 60)
    }
    #expect(r.atEnd && !r.playing && r.bookFraction == 1)
    r.play(now)
    #expect(!r.playing)
}

func onCard() -> Reader {
    let c = chapter("C", ["go", "Name: Kim\nAge: 28", "after words"], cards: [1])
    let r = reader([c])
    r.play(0)
    r.tick(r.deadline)
    #expect(r.token.tag == .card)
    return r
}

@Test func cardMovesOnByItself() {
    let r = onCard()
    let end = r.deadline
    #expect(abs(r.cardRemaining(at: end - 1).seconds - 1) < 1e-9)
    r.tick(end - 0.01)
    #expect(r.token.tag == .card)
    r.tick(end)
    #expect(r.token.text == "after")
}

@Test func tappingSpaceSkipsACard() {
    let r = onCard()
    r.spaceDown(1)
    r.spaceUp(1.1)
    #expect(r.token.text == "after" && r.playing)
}

@Test func holdingSpaceKeepsACardOpen() {
    let r = onCard()
    let now = r.deadline - 1
    r.spaceDown(now)
    r.spaceDown(now + 0.2)  // key repeat
    r.tick(now + 30)
    #expect(r.token.tag == .card && r.holding)
    r.spaceUp(now + 30)
    r.tick(now + 30.9)
    #expect(r.token.tag == .card)
    r.tick(now + 31)
    #expect(r.token.text == "after")
}

@Test func timeLeftCountsDown() {
    let r = reader([long])
    let all = r.secondsLeftInChapter
    #expect(abs(all - long.tokens.reduce(0) { $0 + $1.weight } * 0.2) < 1e-6)
    r.play(0)
    r.tick(r.deadline)
    #expect(r.secondsLeftInChapter < all)
}

@Test func anchorRangeCountsScalarsNotCharacters() {
    #expect(Token(text: "“Hello", anchor: 2).anchorRange == NSRange(location: 2, length: 1))
    #expect(Token(text: "👍yes", anchor: 2).anchorRange == NSRange(location: 3, length: 1))
    #expect(Token(text: "", anchor: 4).anchorRange.length == 0)
}

// MARK: Stepping

@Test func steppingPausesAndMovesOneWord() {
    let r = reader([long])
    r.play(0)
    r.step(by: 1)
    #expect(!r.playing && r.index == 1)
    r.step(by: -1)
    #expect(r.index == 0)
}

@Test func steppingStopsAtChapterEdges() {
    let c0 = chapter("A", ["one two three"])
    let r = reader([c0, chapter("B", ["x y"])])
    r.step(by: -1)
    #expect((r.chapterIndex, r.index) == (0, 0))
    r.jump(to: 2)
    for _ in 0..<5 { r.step(by: 1) }
    #expect(r.chapterIndex == 0 && r.token.text == "three")
}

@Test func steppingSkipsBlankPauses() {
    let pause = { Token(text: "", tag: .pause, weight: 6, sentence: 0, paragraph: 0) }
    let word = { Token(text: $0, weight: 1, sentence: 0, paragraph: 0) }
    let c = Chapter(
        title: "P", paragraphs: [Paragraph(start: 0, hash: "p")],
        tokens: [word("a"), pause(), word("b"), pause()])
    let r = reader([c])
    r.step(by: 1)
    #expect(r.token.text == "b")
    r.step(by: -1)
    #expect(r.token.text == "a")
}

@Test func steppingOntoACardShowsItPaused() {
    let c = chapter("C", ["go", "Name: Kim", "after words"], cards: [1])
    let r = reader([c])
    r.play(0)
    r.step(by: 1)
    #expect(r.token.tag == .card && !r.playing)
    r.step(by: 1)
    #expect(r.token.text == "after")
}

@Test func steppingEndsACardHold() {
    let r = onCard()
    r.spaceDown(r.deadline - 1)
    #expect(r.holding)
    r.step(by: 1)
    #expect(!r.holding && !r.playing)
}

@Test func jumpClampsAndAvoidsPauses() {
    let c = chapter("J", ["a b | c d"])
    let r = reader([c])
    r.play(0)
    r.jump(to: -5)
    #expect(r.index == 0 && !r.playing)
    r.jump(to: 9999)
    #expect(r.index == c.tokens.count - 2)
    #expect(r.token.tag != .pause)
    r.jump(to: c.tokens.count - 1)
    #expect(r.index == c.tokens.count - 2)
}

// MARK: Tap and hold

@Test func spacePlaysOnKeyDownAndALongFirstPressChangesNothing() {
    let r = reader([long])
    r.spaceDown(0)
    #expect(r.playing && !r.slowed)
    r.spaceUp(5)
    #expect(r.playing && !r.slowed)
}

@Test func aTapPausesAndAHoldDoesNot() {
    for (held, playing) in [(0.05, false), (Reader.holdSeconds - 0.01, false), (Reader.holdSeconds + 0.01, true), (4, true)] {
        let r = reader([long])
        r.play(0)
        r.spaceDown(0.1)
        #expect(r.playing && r.slowed)
        r.spaceUp(0.1 + held)
        #expect(r.playing == playing && !r.slowed, "held for \(held) s")
    }
}

@Test(arguments: [300, 600], [60.0, 120.0])
func holdingSpaceIsExactlyHalfSpeedThenFullAgain(wpm: Int, hz: Double) {
    let r = reader([long], wpm: wpm)
    r.play(0)
    var now = 0.0
    func read(_ seconds: Double, unit: Double) {
        while !r.tick(now, frame: 1 / hz) { now += 1 / hz }
        let began = now
        var expected = 0.0
        while now - began < seconds {
            now += 1 / hz
            let before = r.index
            if r.tick(now, frame: 1 / hz) {
                expected += long.tokens[before].weight * unit
                #expect(abs(now - began - expected) < 1.01 / hz + 1e-6)
            }
        }
        #expect(expected > seconds / 2)
    }
    while now < Reader.rampSeconds + 1 {
        now += 1 / hz
        r.tick(now, frame: 1 / hz)
    }
    r.spaceDown(now)
    read(60, unit: 120 / Double(wpm))
    r.spaceUp(now)
    read(30, unit: 60 / Double(wpm))
}

@Test func switchingSpeedByHoldIsInstantAndKeepsTheWordsShare() {
    let r = reader([long])
    r.play(0)
    let left = r.deadline - 0.1
    r.spaceDown(0.1)
    #expect(abs(r.deadline - 0.1 - left * 2) < 1e-9)
    r.spaceDown(0.15)  // key repeat
    #expect(abs(r.deadline - 0.1 - left * 2) < 1e-9)
    r.spaceUp(0.4)
    #expect(abs(r.deadline - 0.4 - (left * 2 - 0.3) / 2) < 1e-9)
}

@Test func aHoldThatRunsIntoACardRunsItAtHalfSpeed() {
    let c = chapter("C", ["go", "Name: Kim", "after words"], cards: [1])
    let r = reader([c])
    r.play(0)
    r.spaceDown(0.01)
    r.tick(r.deadline)
    let shown = r.deadline - 10 * 60 / 300 * 2
    #expect(r.token.tag == .card && r.slowed && !r.holding)
    r.spaceUp(shown + 1)
    #expect(r.playing && !r.slowed && abs(r.deadline - (shown + 1 + 1.5)) < 1e-9)
}

@Test func pausingAnyOtherWayEndsAHold() {
    for stop in [{ $0.pause() }, { $0.step(by: 1) }, { $0.jump(to: 9) }, { $0.go(toChapter: 0) }] as [(Reader) -> Void] {
        let r = reader([long])
        r.play(0)
        r.spaceDown(0.1)
        stop(r)
        #expect(!r.slowed && !r.playing)
        r.spaceUp(3)
        #expect(!r.playing, "the key coming up later does nothing")
    }
}

@Test func withoutTheRampEveryWordIsFullSpeed() {
    let r = reader([long])
    r.rampEnabled = false
    r.play(10)
    #expect(r.ramp(at: 10) == 1 && abs(r.deadline - 10.2) < 1e-9)
}

// MARK: Sentences and chapters

@Test func skipGoesToTheNextSentenceAcrossChaptersAndStopsAtTheEnd() {
    let r = reader([chapter("A", ["one two | three four", "five"]), chapter("B", ["six seven"])])
    var seen: [String] = []
    for _ in 0..<4 {
        r.skip(0)
        seen.append(r.token.text)
    }
    #expect(seen == ["three", "five", "six", "six"])
    #expect(r.chapterIndex == 1 && r.index == 0)
}

@Test func skipAndRewindAreOppositesAndKeepPlaying() {
    let r = reader([chapter("A", ["one two | three four | five six"])])
    r.play(0)
    r.skip(1)
    #expect(r.token.text == "three" && r.playing && abs(r.deadline - (1 + r.token.weight * 0.2 * 1.6)) < 1e-9)
    r.rewind(2)
    #expect(r.token.text == "one" && r.playing)
}

@Test func goingToAChapterLandsPausedOnItsFirstWord() {
    let r = reader([chapter("A", ["a a"]), chapter("B", ["b b"]), chapter("C", ["c c"])])
    r.play(0)
    r.go(toChapter: 2)
    #expect((r.chapterIndex, r.index) == (2, 0) && !r.playing)
    r.go(toChapter: 7)
    r.go(toChapter: -1)
    #expect(r.chapterIndex == 2)
}

// MARK: A word that looks like the one before it

@Test func aRepeatedWordBlinks() {
    let r = reader([chapter("Loud", ["Bang! Bang! went it"])], wpm: 300)
    r.rampEnabled = false
    r.play(0)
    #expect(!r.blank(at: 0), "nothing came before it")
    r.tick(0.2)
    #expect(r.index == 1 && r.blank(at: 0.2) && r.blank(at: 0.24))
    #expect(!r.blank(at: 0.27), "back well before its time is up")
    r.tick(0.47)
    #expect(r.index == 2 && !r.blank(at: 0.47), "a new word needs no blink")
}

@Test func aBlinkNeverTakesMostOfAWord() {
    let r = reader([chapter("Loud", ["I I I I"])], wpm: 1000)
    r.rampEnabled = false
    r.play(0)
    r.tick(0.0601)
    #expect(r.index == 1 && r.blank(at: 0.0601))
    #expect(!r.blank(at: 0.09), "a 78 ms word is blank for a third of it at most")
}

@Test func aPausedWordIsNeverBlank() {
    let r = reader([chapter("Loud", ["Bang! Bang! went it"])], wpm: 300)
    r.rampEnabled = false
    r.play(0)
    r.tick(0.2)
    r.pause()
    #expect(!r.blank(at: 0.2))
}

// MARK: Playing again after a break

private let story = chapter("Story", ["one two three | four five six seven eight nine"])

/// Playing, then stopped on "seven" at about 1.5 s.
private func stoppedOnSeven() -> (Reader, Double) {
    let r = reader([story])
    r.rampEnabled = false
    r.play(0)
    var now = 0.0
    while r.token.text != "seven" { now += 0.01; r.tick(now) }
    r.pause()
    return (r, now)
}

@Test func aLongBreakStartsTheSentenceAgain() {
    let (r, now) = stoppedOnSeven()
    #expect(r.token.text == "seven", "it still shows the word you stopped at")
    r.play(now + 60)
    #expect(r.token.text == "four")
}

@Test func aShortBreakCarriesOnFromTheSameWord() {
    let (r, now) = stoppedOnSeven()
    r.play(now + 2)
    #expect(r.token.text == "seven")
}

@Test func aBookOpenedAgainStartsTheSentenceAgain() {
    let (old, _) = stoppedOnSeven()
    let r = reader([story], at: old.position)
    #expect(r.token.text == "seven")
    r.play(0)
    #expect(r.token.text == "four")
}

@Test func aWordYouPickedIsWhereItStarts() {
    for pick in [{ $0.jump(to: 7) }, { $0.step(by: 1); $0.step(by: -1) }] as [(Reader) -> Void] {
        let (r, now) = stoppedOnSeven()
        pick(r)
        let picked = r.index
        r.play(now + 60)
        #expect(r.index == picked)
    }
}

@Test func aLongBreakOnACardStaysOnIt() {
    let r = reader([chapter("Card", ["one two", "Name: Dave", "three"], cards: [1])])
    r.rampEnabled = false
    r.play(0)
    var now = 0.0
    while r.token.tag != .card { now += 0.01; r.tick(now) }
    r.pause()
    r.play(now + 60)
    #expect(r.token.tag == .card)
}
