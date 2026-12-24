import AppKit
import PlayerCore

extension SelfTest {
    /// Opened on a home whose `progress.json` is spoilt. `--phase unreadable`: it can't be read, and must be left alone.
    /// `--phase damaged`: it can be, and must be copied before anything is saved.
    /// `--phase both`: so is `settings.json`, and the library must say both. `--out DIR` keeps stills.
    static func damage(_ app: AppDelegate) async -> Bool {
        let model = app.model
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        let phase = value("--phase") ?? ""
        let fm = FileManager.default
        let file = model.library.root.appending(path: "progress.json")
        let out = value("--out").map { URL(filePath: $0) }
        let recorder = app.window.contentView.flatMap { try? Recorder(view: $0, to: fm.temporaryDirectory.appending(path: "unused.mp4")) }
        func shown(_ name: String) async -> Bool {
            let seen = await until(2) { model.problem.map { isOnScreen($0, in: app.window.contentView) } ?? false }
            if let out { recorder?.still(out.appending(path: "damage-\(phase)-\(name).png")) }
            return seen
        }

        check("the library says so: \"\(model.problem ?? "none")\"", await shown("library"))
        if phase == "both" {
            let said = model.problem ?? ""
            check("it names the places and the settings", said.contains("Your reading places") && said.contains("Your settings"))
            return ok
        }
        if phase == "unreadable" {
            // Readable from here on, as after a passing fault: what the app holds is still empty.
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        let before = try? Data(contentsOf: file)
        guard openBook(model), let reader = model.reader else { return false }
        check("opening a book clears the message", model.problem == nil)
        press(49, " ")
        _ = await until(3) { reader.index > 5 }
        press(49, " ")
        press(53)
        check("Esc goes back to the library", await until(2) { model.screen == .library })
        let after = try? Data(contentsOf: file)
        if phase == "unreadable" {
            check("the file is untouched", before != nil && after == before)
            check("and it says nothing was saved: \"\(model.problem ?? "none")\"", await shown("after"))
        } else {
            let copies = ((try? fm.contentsOfDirectory(at: model.library.root, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("progress.damaged") }
            check("one copy of the damaged file is kept", copies.count == 1 && (try? Data(contentsOf: copies[0])) == before)
            check("the new place is saved", model.library.loadProgress().places[reader.book.id]?.position == reader.position)
        }
        return ok
    }
}
