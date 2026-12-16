import Foundation
import Testing

@testable import PlayerCore

private let titles = (1...130).map { "Chapter \($0)" }

@Test func aBlankQueryKeepsEveryChapterInOrder() {
    #expect(ChapterFilter.matches("", in: titles) == Array(titles.indices))
    #expect(ChapterFilter.matches("  ", in: titles) == Array(titles.indices))
}

@Test func aNumberFindsThatChapterThenItsNeighboursByPrefix() {
    let found = ChapterFilter.matches("12", in: titles)
    #expect(found.first == 11)
    #expect(Array(found[1...10]) == Array(119...128))
    // Then titles that merely contain it: "Chapter 112".
    #expect(found.last == 111 && found.count == 12)
}

@Test func aNumberAlsoMatchesTitlesContainingIt() {
    let named = ["Prologue", "Two", "Part 12 begins", "Four"]
    #expect(ChapterFilter.matches("2", in: named) == [1, 2])
    #expect(ChapterFilter.matches("12", in: named) == [2])
}

@Test func aTitlesOwnNumberBeatsItsRow() {
    let offset = ["Prologue", "Chapter 1: Crimson", "Chapter 2: Situation", "Chapter 3: Melissa"]
    #expect(ChapterFilter.matches("2", in: offset) == [2, 1])
    let part = (1...30).map { "Chapter \($0)" } + ["Chapter 31: In Modern Day (12)"]
    #expect(ChapterFilter.matches("12", in: part) == [11, 30])
}

@Test func wordsMatchInAnyOrderIgnoringCaseAndAccents() {
    let named = ["The Café Murder", "Murder at Sea", "Café Society"]
    #expect(ChapterFilter.matches("cafe", in: named) == [0, 2])
    #expect(ChapterFilter.matches("MURDER the", in: named) == [0])
    #expect(ChapterFilter.matches("murder cafe", in: named) == [0])
}

@Test func nothingMatchingGivesNothing() {
    #expect(ChapterFilter.matches("zebra", in: titles).isEmpty)
    #expect(ChapterFilter.matches("999", in: titles).isEmpty)
}

@Test func fifteenHundredTitlesAreFast() {
    let many = (1...1500).map { "Chapter \($0): the long road home" }
    #expect(ChapterFilter.matches("12", in: many).first == 11)
    // Best of ten: other tests run at the same time.
    let best = (0..<10).map { _ in ContinuousClock().measure { _ = ChapterFilter.matches("12", in: many) } }.min()!
    #expect(best < .milliseconds(10))
}
