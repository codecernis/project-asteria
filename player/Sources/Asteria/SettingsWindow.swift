import AppKit
import PlayerCore
import SwiftUI

enum SettingsTab: String, CaseIterable {
    case reading = "Reading", appearance = "Appearance", library = "Library"
    var symbol: String {
        switch self {
        case .reading: "book"
        case .appearance: "textformat"
        case .library: "books.vertical"
        }
    }
}

extension AppModel {
    /// ⌘, : one window, made on first use and brought back after that.
    func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: SettingsView.width, height: 400),
                styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Settings"
            // One surface from the top edge down, like the main window.
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.appearance = Theme.appearance
            window.backgroundColor = Theme.base
            window.isReleasedWhenClosed = false
            // The window follows the content's height as rows come and go.
            let host = NSHostingController(rootView: SettingsView(model: self))
            host.sizingOptions = [.preferredContentSize]
            window.contentViewController = host
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    static let width: CGFloat = 520
    let model: AppModel

    private var settings: PlayerCore.Settings { model.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Tabs(model: model)
            switch model.settingsTab {
            case .reading: reading
            case .appearance: appearance
            case .library: library
            }
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 24)
        .frame(width: Self.width, alignment: .leading)
        .background(Color(\.base))
        // The colours aren't observed, so a new theme is a new page.
        .id(settings.theme)
        .preferredColorScheme(Theme.scheme)
    }

    private func sample(plays: Bool) -> some View {
        SamplePlayer(settings: settings, wpm: wpm.wrappedValue, plays: plays)
            .frame(height: 112).frame(maxWidth: .infinity)
            .clipShape(.rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(\.surface)))
            .accessibilityHidden(true)
    }

    // MARK: Reading

    /// What a new book would really open at.
    private var wpm: Binding<Int> {
        Binding(
            get: { min(max(settings.defaultWpm ?? model.progress.wpm, 100), 1000) },
            set: { value in model.change { $0.defaultWpm = value } })
    }

    @ViewBuilder private var reading: some View {
        sample(plays: true)
        Rows {
            Row("Default speed", help: "For books you haven't opened yet.") {
                Text("\(wpm.wrappedValue) wpm").font(.callout.monospacedDigit()).foregroundStyle(Color(\.subtext))
                    .contentTransition(.numericText(value: Double(wpm.wrappedValue)))
                    .animation(Motion.snap, value: wpm.wrappedValue)
                // Two plain buttons: they match the other controls, and the window can be read by accessibility.
                StepButton(symbol: "minus", label: "Slower", enabled: wpm.wrappedValue > 100) { wpm.wrappedValue = max(wpm.wrappedValue - 25, 100) }
                StepButton(symbol: "plus", label: "Faster", enabled: wpm.wrappedValue < 1000) { wpm.wrappedValue = min(wpm.wrappedValue + 25, 1000) }
            }
            Line()
            toggle("Start slowly after a pause", settings.rampUp) { on in model.change { $0.rampUp = on } }
            Line()
            Row("Pauses at punctuation") {
                Choice(title: "Pauses", options: [("Short", .short), ("Normal", .normal), ("Long", .long)], picked: settings.pauses) { pick in
                    model.change { $0.pauses = pick }
                }
            }
            Line()
            Row("Status windows stay up") {
                Choice(
                    title: "Status windows", options: [("Shorter", .shorter), ("Normal", .normal), ("Longer", .longer), ("Until Space", .wait)],
                    picked: settings.cards
                ) { pick in model.change { $0.cards = pick } }
            }
        }
        Rows {
            toggle("Stop at the end of each chapter", settings.stopsAtChapterEnd) { on in model.change { $0.stopsAtChapterEnd = on } }
            Line()
            Row("Stop if I nod off", help: "At a chapter's end, after this long without a key.") {
                Choice(title: "Nod off", options: [("Never", 0), ("10 min", 10), ("20", 20), ("30", 30)], picked: settings.idleMinutes) { pick in
                    model.change { $0.idleMinutes = pick }
                }
            }
        }
    }

    // MARK: Appearance

    @ViewBuilder private var appearance: some View {
        sample(plays: false)
        Rows {
            HStack(spacing: 12) {
                ForEach(PlayerCore.Settings.ThemeName.allCases, id: \.self) { name in
                    ThemeButton(name: name, face: settings.font, picked: settings.theme == name) { model.change { $0.theme = name } }
                }
            }
            .padding(.vertical, 12)
            Line()
            Row("Typeface") {
                Choice(title: "Typeface", options: [("Serif", .serif), ("Sans", .sans), ("Rounded", .rounded)], picked: settings.font) { pick in
                    model.change { $0.font = pick }
                }
            }
            Line()
            Row("Text size", help: "Also ↑ and ↓ while you read.") {
                Text(settings.textScale.formatted(.percent.precision(.fractionLength(0)))).font(.callout.monospacedDigit()).foregroundStyle(Color(\.subtext))
                StepButton(symbol: "minus", label: "Smaller", enabled: settings.textScale > PlayerCore.Settings.textScales.lowerBound + 0.01) {
                    model.changeText(by: -PlayerCore.Settings.textStep)
                }
                StepButton(symbol: "plus", label: "Bigger", enabled: settings.textScale < PlayerCore.Settings.textScales.upperBound - 0.01) {
                    model.changeText(by: PlayerCore.Settings.textStep)
                }
            }
        }
        Rows {
            toggle("Show guide lines", settings.guides) { on in model.change { $0.guides = on } }
            Line()
            toggle("Show the minimap", model.minimapVisible) { on in
                if on != model.minimapVisible { model.toggleMinimap() }
            }
            Line()
            toggle("Show the keys while paused", settings.keyHints) { on in model.change { $0.keyHints = on } }
            Line()
            toggle("Only the word while reading", settings.wordOnly) { on in model.change { $0.wordOnly = on } }
        }
    }

    // MARK: Library

    @ViewBuilder private var library: some View {
        Rows {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    label("Library folder")
                    Spacer(minLength: 8)
                    RowButton(title: "Choose…") { model.chooseLibraryFolder(in: model.settingsWindow) }
                    RowButton(title: "Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([model.libraryFolder])
                    }
                    if model.libraryFolder != model.library.defaultFolder {
                        RowButton(title: "Use Default") { model.useLibraryFolder(nil) }
                    }
                }
                PathText(url: model.libraryFolder)
                help("Changing this doesn't move any books.")
            }
            .padding(.vertical, 12)
        }
        Rows {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    label("Watched folder")
                    Spacer()
                    SwitchButton(title: "Watched folder", on: settings.watching) { model.setWatching(!settings.watching, in: model.settingsWindow) }
                }
                HStack(spacing: 8) {
                    if let path = settings.watchFolder {
                        PathText(url: URL(filePath: path, directoryHint: .isDirectory))
                    } else {
                        Text("No folder chosen").font(.callout).foregroundStyle(Color(\.faint))
                    }
                    Spacer(minLength: 8)
                    RowButton(title: "Choose…") { model.chooseWatchedFolder(in: model.settingsWindow) }
                }
                help("New EPUBs dropped here are imported by themselves.")
                if model.watchMissing && settings.watching { problem("This folder can't be found.") }
                if let text = model.watchProblem { problem(text) }
            }
            .padding(.vertical, 12)
        }
    }

    // MARK: Pieces

    private func toggle(_ title: String, _ on: Bool, set: @escaping (Bool) -> Void) -> some View {
        Row(title) { SwitchButton(title: title, on: on) { set(!on) } }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.body).foregroundStyle(Color(\.text))
    }

    private func help(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Color(\.faint))
    }

    private func problem(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Color(\.error))
    }
}

/// Reading, Appearance, Library.
private struct Tabs: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SettingsTab.allCases, id: \.self) { tab in
                let on = tab == model.settingsTab
                Button { model.settingsTab = tab } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.symbol).font(.system(size: 17)).frame(height: 20)
                        Text(tab.rawValue).font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(Color(on ? \.text : \.faint))
                    .frame(width: 92, height: 48)
                    .background(on ? Color(\.surface) : .clear, in: .rect(cornerRadius: 10))
                    .contentShape(.rect)
                }
                .buttonStyle(PressStyle()).focusable(false)
                .accessibilityLabel(tab.rawValue).accessibilityValue(on ? "on" : "off")
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// A group of rows on one panel.
private struct Rows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(\.mantle), in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(\.surface).opacity(0.6)))
    }
}

private struct Line: View {
    var body: some View { Rectangle().fill(Color(\.surface).opacity(0.6)).frame(height: 1) }
}

private struct Row<Control: View>: View {
    let title: String
    let help: String?
    let control: Control

    init(_ title: String, help: String? = nil, @ViewBuilder control: () -> Control) {
        (self.title, self.help, self.control) = (title, help, control())
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundStyle(Color(\.text))
                if let help { Text(help).font(.caption).foregroundStyle(Color(\.faint)) }
            }
            Spacer(minLength: 8)
            control
        }
        .frame(minHeight: help == nil ? 40 : 48)
    }
}

/// One of a few, side by side, with the pick sliding between them.
struct Choice<Value: Hashable>: View {
    let title: String
    let options: [(name: String, value: Value)]
    let picked: Value
    let pick: (Value) -> Void
    @Namespace private var slide

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let on = option.value == picked
                Button { pick(option.value) } label: {
                    Text(option.name).font(.callout.weight(on ? .medium : .regular)).foregroundStyle(Color(on ? \.text : \.subtext))
                        .padding(.horizontal, 10).frame(height: 22)
                        .background {
                            if on { Capsule().fill(Color(\.surface)).matchedGeometryEffect(id: "pick", in: slide) }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain).focusable(false)
                .accessibilityLabel("\(title): \(option.name)").accessibilityValue(on ? "on" : "off")
            }
        }
        .padding(2)
        .background(Color(\.base), in: .capsule)
        .overlay(Capsule().strokeBorder(Color(\.surface)))
        .animation(Motion.snap, value: picked)
    }
}

/// A small page in the theme's own colours.
private struct ThemeButton: View {
    let name: PlayerCore.Settings.ThemeName
    let face: PlayerCore.Settings.ReadingFont
    let picked: Bool
    let action: () -> Void

    var body: some View {
        let colours = Palette.named(name)
        Button(action: action) {
            VStack(spacing: 6) {
                (Text("w").foregroundStyle(Color(nsColor: NSColor(hex: colours.text)))
                    + Text("o").foregroundStyle(Color(nsColor: NSColor(hex: colours.place)))
                    + Text("rd").foregroundStyle(Color(nsColor: NSColor(hex: colours.text))))
                    .font(.system(size: 20, weight: .medium, design: Theme.design(face)))
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .background(Color(nsColor: NSColor(hex: colours.page)), in: .rect(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(\.text).opacity(0.15)))
                    .padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(picked ? Color(\.text) : .clear, lineWidth: 2))
                Text(name.rawValue.capitalized).font(.caption).foregroundStyle(Color(picked ? \.text : \.faint))
            }
        }
        .buttonStyle(PressStyle()).focusable(false)
        .accessibilityLabel("Theme: \(name.rawValue.capitalized)").accessibilityValue(picked ? "on" : "off")
    }
}

/// Drawn here, not SwiftUI's own switch: it takes the app's colours in dark mode and can be read by accessibility.
struct SwitchButton: View {
    let title: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Capsule().fill(Color(on ? \.teal : \.surface)).frame(width: 40, height: 22)
                .overlay(alignment: .leading) {
                    Circle().fill(Color(on ? \.mantle : \.subtext)).frame(width: 16, height: 16).padding(3).offset(x: on ? 18 : 0)
                }
                .animation(Motion.settle, value: on)
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityLabel(title).accessibilityValue(on ? "on" : "off")
    }
}

/// One line, `~` for the home folder, the middle cut out if it's long, the whole path on hover.
struct PathText: View {
    let url: URL

    var body: some View {
        Text((url.path as NSString).abbreviatingWithTildeInPath)
            .font(.callout).foregroundStyle(Color(\.subtext))
            .lineLimit(1).truncationMode(.middle)
            .help(url.path)
    }
}

struct StepButton: View {
    let symbol: String
    let label: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.caption.weight(.bold)).foregroundStyle(Color(\.text))
                .frame(width: 26, height: 22).background(Color(\.surface), in: .capsule)
        }
        .buttonStyle(PressStyle()).focusable(false).disabled(!enabled).opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(label)
    }
}
