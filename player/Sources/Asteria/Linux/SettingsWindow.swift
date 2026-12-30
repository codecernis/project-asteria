import CGtk
import Foundation
import PlayerCore

/// Settings, in three pages. Every choice is saved and put to use at once.
final class SettingsWindow {
    let widget: Widget
    private let model: AppModel
    private let page: Widget
    private let sample = SamplePlayer()
    private let sampleBox: Widget

    private var settings: PlayerCore.Settings { model.settings }

    init(model: AppModel) {
        self.model = model
        widget = gtk_window_new()
        style(widget, "asteria")
        let window = widget.to(GtkWindow.self)
        gtk_window_set_title(window, "Asteria Settings")
        gtk_window_set_resizable(window, 0)
        gtk_window_set_hide_on_close(window, 1)
        gtk_window_set_transient_for(window, model.mainWindow?.to(GtkWindow.self))
        let bar = gtk_header_bar_new()!
        gtk_header_bar_set_title_widget(bar.opaque, label("Settings", css: "bar-chapter"))
        gtk_window_set_titlebar(window, bar)

        let tabs = stack(GTK_ORIENTATION_HORIZONTAL, 4)
        gtk_widget_set_halign(tabs, GTK_ALIGN_CENTER)
        for tab in SettingsTab.allCases {
            let b = button(tab.rawValue, css: "tab") { model.settingsTab = tab }
            gtk_box_append(tabs.to(GtkBox.self), b)
            observe { model.settingsTab == tab ? gtk_widget_add_css_class(b, "on") : gtk_widget_remove_css_class(b, "on") }
        }
        sampleBox = gtk_overlay_new()
        gtk_overlay_set_child(sampleBox.opaque, sample.word.widget)
        gtk_overlay_add_overlay(sampleBox.opaque, passive(canvas { cr, w, h in
            outline(cr, Ink(\.surface), CGRect(x: 0, y: 0, width: w, height: h), radius: 0)
        }))
        gtk_widget_set_size_request(sampleBox, -1, 112)

        page = stack(GTK_ORIENTATION_VERTICAL, 16)
        let all = stack(GTK_ORIENTATION_VERTICAL, 16, [tabs, sampleBox, page])
        margins(all, top: 4, bottom: 24, sides: 24)
        gtk_widget_set_size_request(all, 480, -1)
        gtk_window_set_child(window, all)

        onKeys(widget, down: { [widget] value, _, state in
            let ctrl = state.rawValue & GDK_CONTROL_MASK.rawValue != 0
            guard value == 0xFF1B || ctrl && gdk_keyval_to_lower(value) == 0x77 else { return false }
            gtk_window_close(widget.to(GtkWindow.self))
            return true
        }, up: { _, _, _ in false })
        onNotify(widget.raw, "is-active") { [unowned self] in follow() }
        lastWpm = model.progress.wpm
        observe { [unowned self] in build() }
    }

    func present() {
        if lastWpm != model.progress.wpm {
            lastWpm = model.progress.wpm
            build()
        }
        gtk_window_present(widget.to(GtkWindow.self))
    }

    /// Only while this window is the one in use: the book must never have to share.
    private func follow() {
        let active = gtk_window_is_active(widget.to(GtkWindow.self)) != 0
        sample.show(settings, wpm: wpm, plays: active && model.settingsTab == .reading)
    }

    /// The speed last read at, looked up when the window opens. Watching it would rebuild this page, open or not, each time
    /// a place is saved, which is every few seconds of reading.
    private var lastWpm = 0
    /// For a self-test.
    private(set) var builds = 0

    private func build() {
        builds += 1
        clear(page)
        let shown =
            switch model.settingsTab {
            case .reading: reading()
            case .appearance: appearance()
            case .library: library()
            }
        for part in shown { gtk_box_append(page.to(GtkBox.self), part) }
        show(sampleBox, model.settingsTab != .library)
        follow()
    }

    // MARK: Reading

    /// What a new book would really open at.
    private var wpm: Int { min(max(settings.defaultWpm ?? lastWpm, 100), 1000) }

    private func reading() -> [Widget] {
        let model = model
        let now = wpm
        return [
            rows([
                row("Default speed", help: "For books you haven't opened yet.", [
                    label("\(now) wpm", css: "subtext"),
                    step("−", enabled: now > 100) { model.change { $0.defaultWpm = max(now - 25, 100) } },
                    step("+", enabled: now < 1000) { model.change { $0.defaultWpm = min(now + 25, 1000) } },
                ]),
                toggle("Start slowly after a pause", settings.rampUp) { on in model.change { $0.rampUp = on } },
                row("Pauses at punctuation", [
                    choice([("Short", .short), ("Normal", .normal), ("Long", .long)], settings.pauses) { pick in model.change { $0.pauses = pick } }
                ]),
                row("Status windows stay up", [
                    choice([("Shorter", .shorter), ("Normal", .normal), ("Longer", .longer), ("Until Space", .wait)], settings.cards) { pick in
                        model.change { $0.cards = pick }
                    }
                ]),
            ]),
            rows([
                toggle("Stop at the end of each chapter", settings.stopsAtChapterEnd) { on in model.change { $0.stopsAtChapterEnd = on } },
                row("Stop if I nod off", help: "At a chapter's end, after this long without a key.", [
                    choice([("Never", 0), ("10 min", 10), ("20", 20), ("30", 30)], settings.idleMinutes) { pick in model.change { $0.idleMinutes = pick } }
                ]),
            ]),
        ]
    }

    // MARK: Appearance

    private func appearance() -> [Widget] {
        let model = model
        typealias S = PlayerCore.Settings
        let themes = stack(GTK_ORIENTATION_HORIZONTAL, 12, S.ThemeName.allCases.map(theme))
        gtk_box_set_homogeneous(themes.to(GtkBox.self), 1)
        margins(themes, top: 12, bottom: 12)
        return [
            rows([
                themes,
                row("Typeface", [choice([("Serif", .serif), ("Sans", .sans), ("Rounded", .rounded)], settings.font) { pick in model.change { $0.font = pick } }]),
                row("Text size", help: "Also ↑ and ↓ while you read.", [
                    label(settings.textScale.formatted(.percent.precision(.fractionLength(0))), css: "subtext"),
                    step("−", enabled: settings.textScale > S.textScales.lowerBound + 0.01) { model.changeText(by: -S.textStep) },
                    step("+", enabled: settings.textScale < S.textScales.upperBound - 0.01) { model.changeText(by: S.textStep) },
                ]),
            ]),
            rows([
                toggle("Show guide lines", settings.guides) { on in model.change { $0.guides = on } },
                toggle("Show the minimap", model.minimapVisible) { on in if on != model.minimapVisible { model.toggleMinimap() } },
                toggle("Show the keys while paused", settings.keyHints) { on in model.change { $0.keyHints = on } },
                toggle("Only the word while reading", settings.wordOnly) { on in model.change { $0.wordOnly = on } },
            ]),
        ]
    }

    /// A small page in the theme's own colours.
    private func theme(_ name: PlayerCore.Settings.ThemeName) -> Widget {
        let colours = Palette.named(name)
        let picked = settings.theme == name
        let face = settings.font
        let w = canvas { cr, w, h in
            let page = CGRect(x: 4, y: 4, width: w - 8, height: 52)
            paint(cr, Ink(colours.page), page, radius: 6)
            outline(cr, Ink(\.text, 0.15), page, radius: 6)
            if picked { outline(cr, Ink(\.text), CGRect(x: 0, y: 0, width: w, height: 60), radius: 9, width: 2) }
            let word = Words(
                [.init(text: "w", ink: Ink(colours.text)), .init(text: "o", ink: Ink(colours.place)), .init(text: "rd", ink: Ink(colours.text))],
                Theme.reading(20, face))
            word.draw(cr, page.midX - word.size.width / 2, page.midY - word.size.height / 2)
            let title = Words(name.rawValue.capitalized, Ink(picked ? \.text : \.faint), Typeface(size: 12))
            title.draw(cr, (w - title.size.width) / 2, 66)
        }
        gtk_widget_set_size_request(w, -1, 84)
        onPress(w) { [model] _, _, _ in model.change { $0.theme = name } }
        return w
    }

    // MARK: Library

    private func library() -> [Widget] {
        let model = model
        func path(_ url: URL) -> Widget {
            let home = NSHomeDirectory()
            let short = url.path == home ? "~" : url.path.hasPrefix(home + "/") ? "~" + url.path.dropFirst(home.count) : url.path
            let l = label(short, css: "subtext")
            gtk_label_set_ellipsize(l.opaque, PANGO_ELLIPSIZE_MIDDLE)
            gtk_widget_set_tooltip_text(l, url.path)
            return l
        }
        func block(_ parts: [Widget]) -> Widget {
            let b = stack(GTK_ORIENTATION_VERTICAL, 6, parts)
            margins(b, top: 12, bottom: 12)
            return b
        }
        var folder = [
            label("Library folder", css: "body"), spacer(), button("Choose…", css: "pill small") { [widget] in model.chooseLibraryFolder(in: widget) },
            button("Show in Files", css: "pill small") { Desktop.open(model.libraryFolder) },
        ]
        if model.libraryFolder != model.library.defaultFolder {
            folder.append(button("Use Default", css: "pill small") { model.useLibraryFolder(nil) })
        }
        var watched = [
            stack(GTK_ORIENTATION_HORIZONTAL, 8, [
                label("Watched folder", css: "body"), spacer(),
                switchButton(settings.watching) { [widget] in model.setWatching(!model.settings.watching, in: widget) },
            ]),
            stack(GTK_ORIENTATION_HORIZONTAL, 8, [
                settings.watchFolder.map { path(URL(filePath: $0, directoryHint: .isDirectory)) } ?? label("No folder chosen", css: "faint"), spacer(),
                button("Choose…", css: "pill small") { [widget] in model.chooseWatchedFolder(in: widget) },
            ]),
            label("New EPUBs dropped here are imported by themselves.", css: "help"),
        ]
        if model.watchMissing, settings.watching { watched.append(label("This folder can't be found.", css: "error")) }
        if let problem = model.watchProblem { watched.append(label(problem, css: "error")) }
        return [
            rows([block([stack(GTK_ORIENTATION_HORIZONTAL, 8, folder), path(model.libraryFolder), label("Changing this doesn't move any books.", css: "help")])]),
            rows([block(watched)]),
        ]
    }

    // MARK: Pieces

    private func rows(_ parts: [Widget]) -> Widget {
        var all: [Widget] = []
        for part in parts {
            if !all.isEmpty { all.append(stack(GTK_ORIENTATION_HORIZONTAL, css: "line")) }
            all.append(part)
        }
        return stack(GTK_ORIENTATION_VERTICAL, 0, all, css: "panel rows")
    }

    private func row(_ title: String, help: String? = nil, _ controls: [Widget]) -> Widget {
        let names = stack(GTK_ORIENTATION_VERTICAL, 2, [label(title, css: "body")] + (help.map { [label($0, css: "help")] } ?? []))
        gtk_widget_set_valign(names, GTK_ALIGN_CENTER)
        let r = stack(GTK_ORIENTATION_HORIZONTAL, 8, [names, spacer()] + controls)
        gtk_widget_set_size_request(r, -1, help == nil ? 40 : 50)
        return r
    }

    private func step(_ sign: String, enabled: Bool, _ act: @escaping Act) -> Widget {
        let b = button(sign, css: "pill small", act)
        gtk_widget_set_sensitive(b, enabled ? 1 : 0)
        return b
    }

    private func toggle(_ title: String, _ on: Bool, set: @escaping (Bool) -> Void) -> Widget { row(title, [switchButton(on) { set(!on) }]) }

    private func switchButton(_ on: Bool, _ act: @escaping Act) -> Widget {
        let w = canvas { cr, _, h in
            let r = CGRect(x: 0, y: (h - 22) / 2, width: 40, height: 22)
            paint(cr, Ink(on ? \.teal : \.surface), r, radius: 11)
            paint(cr, Ink(on ? \.mantle : \.subtext), CGRect(x: on ? 21 : 3, y: r.minY + 3, width: 16, height: 16), radius: 8)
        }
        gtk_widget_set_size_request(w, 40, 22)
        gtk_widget_set_valign(w, GTK_ALIGN_CENTER)
        onPress(w) { _, _, _ in act() }
        return w
    }

    /// One of a few, side by side.
    private func choice<Value: Equatable>(_ options: [(String, Value)], _ picked: Value, _ pick: @escaping (Value) -> Void) -> Widget {
        let c = stack(GTK_ORIENTATION_HORIZONTAL, 0, options.map { name, value in button(name, css: value == picked ? "on" : "off") { pick(value) } }, css: "choice")
        gtk_widget_set_valign(c, GTK_ALIGN_CENTER)
        return c
    }
}

/// The word at the top of Settings: a real reader over a few made-up lines, so a choice can be seen and not guessed at.
final class SamplePlayer {
    let word = WordView()
    private var reader: Reader?
    private var choice: (Pacing, Int, Bool)?
    private var plays = false

    init() {
        word.fixedSize = 30
        word.onFrame = { [unowned self] in frame($0, $1) }
    }

    func show(_ settings: PlayerCore.Settings, wpm: Int, plays: Bool) {
        word.textScale = settings.textScale
        word.guides = settings.guides
        word.needsDisplay = true  // the colours or the typeface may be new
        self.plays = plays
        let pacing = Pacing(pauses: settings.pauses)
        if choice == nil || choice! != (pacing, wpm, settings.rampUp) {
            choice = (pacing, wpm, settings.rampUp)
            begin()
        }
        if plays, reader?.playing == false { reader?.play(Desktop.now()) }
        if !plays { reader?.pause() }
        word.running = plays
    }

    private func begin() {
        guard let choice else { return }
        reader = Sample.reader(wpm: choice.1, pacing: choice.0, ramp: choice.2)
        if !plays { reader?.jump(to: 1) }
        word.token = reader?.token
    }

    private func frame(_ at: Double, _ length: Double) {
        guard let reader else { return }
        if reader.tick(at, frame: length) {
            if reader.atEnd, !reader.playing {
                begin()
                self.reader?.play(at)
            }
            word.token = self.reader?.token
        }
        word.blank = self.reader?.blank(at: at) ?? false
    }
}
