import AppKit
import PlayerCore

extension SelfTest {
    /// `--phase read` reads a little then quits; `--phase check` reopens.
    static func resume(_ model: AppModel) async -> Bool {
        guard openBook(model), let reader = model.reader else { return false }
        if value("--phase") == "read" {
            press(37, "l")
            press(37, "l")
            press(49)
            await wait(7.3)
            // Quit while still reading, the hardest case.
        }
        print("place: chapter \(reader.chapterIndex) token \(reader.index) \"\(reader.token.text)\" playing \(reader.playing)")
        return true
    }
}
