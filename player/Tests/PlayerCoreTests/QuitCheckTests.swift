import Testing
@testable import PlayerCore

@Suite struct QuitCheckTests {
    @Test func nothingWaitingMeansNoWarning() {
        #expect(QuitCheck.warning(handAdded: 0) == nil)
    }

    @Test func oneBook() {
        #expect(QuitCheck.warning(handAdded: 1) == "A book is still importing. Quit anyway, and it won't be added.")
    }

    @Test func severalBooks() {
        #expect(QuitCheck.warning(handAdded: 3) == "3 books are still importing. Quit anyway, and they won't be added.")
    }
}
