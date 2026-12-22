import AppKit
import PlayerCore

/// Checks that need the real window, display link and event queue. Run with
/// `Asteria --selftest <name>`; see scripts/prove.
enum SelfTest {
    static let args = CommandLine.arguments
    static var requested: Bool { args.contains("--selftest") || args.contains("--launch-log") }

    static func value(_ flag: String) -> String? {
        args.firstIndex(of: flag).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
    }

    /// One line per test; each lives in its own file.
    static let tests: [String: (AppDelegate) async -> Bool] = [
        "timing": { await timing($0.model) },
        "anchor": { await anchor($0.model) },
        "keys": { await keys($0.model) },
        "resume": { await resume($0.model) },
        "minimap": minimap,
        "switch": chapterSwitch,
        "mapstate": { await mapstate($0.model) },
        "reimport": { await reimport($0.model) },
        "looks": looks,
        "zoomlook": zoomlook,
        "tap": tap,
        "safety": safety,
        "chapters": chapters,
        "focus": focus,
        "speed": speed,
        "blink": blink,
        "premium": premium,
        "themes": themes,
        "readlook": readlook,
        "demo": demo,
        "import": { await importing($0) },
        "delete": { await deleting($0) },
        "bookmenu": { await bookMenu($0) },
        "stills": { await stills($0) },
        "settings": settings,
        "watch": watch,
        "stressgrid": stressgrid,
        "stressimport": stressimport,
        "stressbad": stressbad,
        "stressspam": stressspam,
        "stressdelete": stressdelete,
        "stressfolder": stressfolder,
        "damage": damage,
        "migrate": { await migrate($0) },
    ]

    static func run(_ app: AppDelegate) {
        if args.contains("--launch-log") { return logLaunch(app) }
        guard let name = value("--selftest") else { return }
        // Using the Mac mid-run must not pause the reader; only the focus test wants that.
        app.model.ignoresFocus = name != "focus"
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            guard let test = tests[name] else {
                print("unknown self-test \(name)")
                exit(1)
            }
            let ok = await test(app)
            print(ok ? "PASS \(name)" : "FAIL \(name)")
            fflush(stdout)
            if ok { NSApp.terminate(nil) } else { exit(1) }
        }
    }

    // MARK: Launch

    static var launchLink: CADisplayLink?
    static var frames = 0

    static func logLaunch(_ app: AppDelegate) {
        launchLink = app.window.contentView?.displayLink(target: LaunchProbe.shared, selector: #selector(LaunchProbe.frame))
        launchLink?.add(to: .main, forMode: .common)
    }

    final class LaunchProbe: NSObject {
        static let shared = LaunchProbe()
        /// The second frame: the first with the library drawn is on screen by then.
        @objc func frame(_: CADisplayLink) {
            SelfTest.frames += 1
            guard SelfTest.frames == 2 else { return }
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
            sysctl(&query, 4, &info, &size, nil, 0)
            let start = info.kp_proc.p_starttime
            let began = Double(start.tv_sec) + Double(start.tv_usec) / 1e6
            print("launch_ms \(Int((Date().timeIntervalSince1970 - began) * 1000))")
            fflush(stdout)
            NSApp.terminate(nil)
        }
    }

    // MARK: Helpers

    static func press(_ code: UInt16, _ chars: String = "", up: Bool = true) {
        send(.keyDown, code, chars)
        if up { send(.keyUp, code, chars) }
    }

    /// US-layout key codes of what the tests type.
    static let codes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14,
        "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27,
        "8": 28, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, " ": 49,
        "0": 29,
    ]

    /// Typed one key at a time through the event queue.
    static func type(_ text: String) {
        for c in text { press(codes[Character(c.lowercased())] ?? 0, String(c)) }
    }

    /// Through the app's event queue, so the real key handling runs.
    static func send(_ type: NSEvent.EventType, _ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = []) {
        let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: (NSApp.delegate as? AppDelegate)?.window.windowNumber ?? 0, context: nil, characters: chars,
            charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        NSApp.postEvent(event, atStart: false)
    }

    /// A click on an inactive window only activates it, so checks that click want the app in front.
    static func foremost(_ app: AppDelegate) async -> Bool {
        NSApp.unhide(nil)
        NSApp.activate()
        app.window.makeKeyAndOrderFront(nil)
        return await until(3) { NSApp.isActive && app.window.isKeyWindow }
    }

    static func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    static func until(_ limit: Double, _ done: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + limit
        while !done() {
            if CACurrentMediaTime() > end { return false }
            await wait(0.005)
        }
        return true
    }

    static func openBook(_ model: AppModel) -> Bool {
        let wanted = value("--book") ?? ""
        guard let book = model.books.first(where: { wanted.isEmpty || $0.id.hasPrefix(wanted) }) else {
            print("no book \(wanted)")
            return false
        }
        model.open(book)
        return model.reader != nil
    }

    /// A real mouse event at a point in the strip's own coordinates, through the app's queue.
    static func mouse(_ type: NSEvent.EventType, in strip: MinimapView, at point: CGPoint) {
        let event = NSEvent.mouseEvent(
            with: type, location: strip.convert(point, to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: strip.window?.windowNumber ?? 0,
            context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
        NSApp.postEvent(event, atStart: false)
    }

    /// The same numbers every run.
    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
