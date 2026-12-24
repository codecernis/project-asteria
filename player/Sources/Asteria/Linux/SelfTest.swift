import CGtk
import Foundation
import PlayerCore

/// `asteria --selftest NAME`: the app tries itself, in its own window, and says what it found. Needs ASTERIA_HOME.
enum SelfTest {
    static let name: String? = arguments.first == "--selftest" ? arguments.dropFirst().first : nil
    static var requested: Bool { name != nil }
    private static var failed = 0

    static func check(_ what: String, _ ok: Bool, _ detail: String = "") {
        if !ok { failed += 1 }
        say("\(ok ? "ok  " : "FAIL") \(what)\(detail.isEmpty ? "" : "  (\(detail))")")
    }

    static func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }

    /// Asks every frame's length until it's so, or the time is up.
    static func until(_ seconds: Double, _ so: () -> Bool) async -> Bool {
        let end = Desktop.now() + seconds
        while !so() {
            if Desktop.now() > end { return false }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return true
    }

    static func run(_ model: AppModel) {
        guard let name else { return }
        // Not Swift's own timers: if they never come back, this is what says so.
        _ = Timer(Double(ProcessInfo.processInfo.environment["ASTERIA_TEST_SECONDS"] ?? "") ?? 60) {
            say("FAIL \(name) didn't finish")
            exit(1)
        }
        model.ignoresFocus = true
        Task {
            switch name {
            case "loop": await loop(model)
            default: check("a test called \(name)", false)
            }
            say(failed == 0 ? "\(name): passed" : "\(name): \(failed) FAILED")
            exit(failed == 0 ? 0 : 1)
        }
    }

    private final class Heard { var lines: [String] = [] }

    /// Everything the shared code waits for has to come back while GTK runs the loop and the frame clock is busy.
    private static func loop(_ model: AppModel) async {
        var frames = 0
        model.wordView.onFrame = { _, _ in frames += 1 }
        model.screen = .reader
        model.wordView.running = true
        check("frames come", await until(3) { frames > 20 }, "\(frames)")

        let from = Desktop.now()
        try? await Task.sleep(for: .milliseconds(200))
        let slept = Desktop.now() - from
        check("a sleep ends on time", slept > 0.19 && slept < 0.3, "\(slept)")

        let number = await Task.detached { 7 }.value
        check("work elsewhere comes back", number == 7)

        var asked = false
        DispatchQueue.main.async { MainActor.assumeIsolated { asked = true } }
        check("the main queue runs", await until(1) { asked })

        var rang = 0.0
        let set = Desktop.now()
        _ = Desktop.after(0.2) { rang = Desktop.now() - set }
        check("a timer rings on time", await until(1) { rang > 0 } && rang > 0.19 && rang < 0.3, "\(rang)")
        var wrong = false
        let stopped = Desktop.after(0.05) { wrong = true }
        stopped.invalidate()
        try? await Task.sleep(for: .milliseconds(120))
        check("a stopped timer stays quiet", !wrong)

        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "echo one; sleep 0.2; echo two"]
        process.standardOutput = pipe
        try? process.run()
        let handle = pipe.fileHandleForReading
        let heard = Heard()
        DispatchQueue.global().async {
            while case let data = handle.availableData, !data.isEmpty {
                let text = String(decoding: data, as: UTF8.self)
                DispatchQueue.main.async { MainActor.assumeIsolated { heard.lines.append(text) } }
            }
            process.waitUntilExit()
            DispatchQueue.main.async { MainActor.assumeIsolated { heard.lines.append("end") } }
        }
        check("another program's lines arrive one by one", await until(3) { heard.lines.last == "end" } && heard.lines.count == 3, "\(heard.lines)")

        let folder = URL(filePath: home!).appending(path: "loop-watch")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var changes = 0
        let events = FolderEvents(folder) { _ in changes += 1 }
        try? "x".write(to: folder.appending(path: "x"), atomically: false, encoding: .utf8)
        check("a folder says it changed", await until(3) { changes > 0 })
        events?.cancel()
        check("frames never stopped", frames > 60, "\(frames)")
        model.wordView.running = false
    }
}
