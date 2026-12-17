import AppKit
import PlayerCore

extension SelfTest {
    /// Stills of everything this screen draws, for checking by eye: the chapter list, the zoom, the half-speed
    /// label, the footer at both window sizes and the text at its smallest and largest.
    static func readlook(_ app: AppDelegate) async -> Bool {
        let model = app.model
        guard let dir = value("--out").map({ URL(filePath: $0) }), let view = app.window.contentView,
            let recorder = try? Recorder(view: view, to: dir.appending(path: "unused.mp4")),
            openBook(model), let reader = model.reader
        else { return false }
        let titles = reader.book.chapters.map(\.title)
        func still(_ name: String) async {
            await wait(0.6)
            recorder.still(dir.appending(path: "\(name).png"))
            print("  \(name).png")
        }
        reader.go(toChapter: min(40, titles.count / 2))
        reader.jump(to: 25)
        model.refresh()
        await still("paused")
        press(17, "t")
        _ = await until(1) { model.chapterListVisible }
        await still("chapters-open")
        type("12")
        await still("chapters-number")
        for _ in 0..<2 { press(51) }
        type("situation")
        await still("chapters-word")
        for _ in 0..<9 { press(51) }
        type("zzqq")
        await still("chapters-none")
        press(53)
        _ = await until(1) { !model.chapterListVisible }

        // The zoom: held with the strip hidden, then shown.
        for hidden in [true, false] {
            if model.minimapVisible == hidden { press(46, "m") }
            _ = await until(1) { model.minimapVisible != hidden }
            send(.keyDown, 46, "m")
            _ = await until(1) { model.zoomVisible }
            await still(hidden ? "zoom-strip-hidden" : "zoom-strip-shown")
            send(.keyUp, 46, "m")
            _ = await until(1) { !model.zoomVisible }
        }

        // Half speed: Space held while playing.
        press(49)
        _ = await until(1) { reader.playing }
        await wait(2.5)
        send(.keyDown, 49, " ")
        _ = await until(1) { reader.slowed }
        await still("half-speed")
        send(.keyUp, 49, " ")
        press(49)
        _ = await until(1) { !reader.playing }

        // The footer at the default and the smallest window, text smallest and largest.
        await still("footer-960x600")
        app.window.setContentSize(NSSize(width: 640, height: 440))
        await still("footer-640x440")
        for scale in [0.6, 1.6] {
            model.change { $0.textScale = scale }
            await still("text-\(scale)-640x440")
        }
        app.window.setContentSize(NSSize(width: 960, height: 600))
        for scale in [0.6, 1.6] {
            model.change { $0.textScale = scale }
            await still("text-\(scale)-960x600")
        }
        // A press on ⌘+ or ⌘− mid-way is covered in `speed`; leave the size as found.
        model.change { $0.textScale = 1 }
        return true
    }
}
