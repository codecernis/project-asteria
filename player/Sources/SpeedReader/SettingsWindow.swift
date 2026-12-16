import AppKit
import PlayerCore
import SwiftUI

extension AppModel {
    /// ⌘, : one window, made on first use and brought back after that.
    func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: SettingsView.width, height: 400),
                styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Settings"
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = Theme.base
            window.isReleasedWhenClosed = false
            // The window follows the content's height as rows come and go.
            let host = NSHostingController(rootView: SettingsView(model: self))
            host.sizingOptions = [.preferredContentSize]
            window.contentViewController = host
            window.center()
            settingsWindow = window
        }
        watchMissing = watchMissing && settings.watching
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    static let width: CGFloat = 460
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            speed
            row("Start slowly after a pause", on: model.settings.rampUp) { on in model.change { $0.rampUp = on } }
            row("Show the minimap", on: model.minimapVisible) { on in
                if on != model.minimapVisible { model.toggleMinimap() }
            }
            library
            watched
        }
        .padding(24)
        .frame(width: Self.width, alignment: .leading)
        .background(Color(\.base))
        .preferredColorScheme(.dark)
    }

    // MARK: Rows

    /// What a new book would really open at.
    private var wpm: Binding<Int> {
        Binding(
            get: { min(max(model.settings.defaultWpm ?? model.progress.wpm, 100), 1000) },
            set: { value in model.change { $0.defaultWpm = value } })
    }

    private var speed: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                label("Default speed")
                Spacer()
                Text("\(wpm.wrappedValue) wpm").font(.callout.monospacedDigit()).foregroundStyle(Color(\.subtext))
                // Two plain buttons: they match the other controls, and the window can be read by accessibility.
                StepButton(symbol: "minus", label: "Slower", enabled: wpm.wrappedValue > 100) { wpm.wrappedValue -= 25 }
                StepButton(symbol: "plus", label: "Faster", enabled: wpm.wrappedValue < 1000) { wpm.wrappedValue += 25 }
            }
            help("For books you haven't opened yet.")
        }
    }

    private func row(_ title: String, on: Bool, set: @escaping (Bool) -> Void) -> some View {
        HStack {
            label(title)
            Spacer()
            toggle(title, on: on, set: set)
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 4) {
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
    }

    private var watched: some View {
        VStack(alignment: .leading, spacing: 4) {
            row("Watched folder", on: model.settings.watching) { model.setWatching($0, in: model.settingsWindow) }
            HStack(spacing: 8) {
                if let path = model.settings.watchFolder {
                    PathText(url: URL(filePath: path, directoryHint: .isDirectory))
                } else {
                    Text("No folder chosen").font(.callout).foregroundStyle(Color(\.overlay))
                }
                Spacer(minLength: 8)
                RowButton(title: "Choose…") { model.chooseWatchedFolder(in: model.settingsWindow) }
            }
            help("New EPUBs dropped here are imported by themselves.")
            if model.watchMissing && model.settings.watching { problem("This folder can't be found.") }
            if let text = model.watchProblem { problem(text) }
        }
    }

    // MARK: Pieces

    private func label(_ text: String) -> some View {
        Text(text).font(.body).foregroundStyle(Color(\.text))
    }

    private func help(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Color(\.subtext))
    }

    private func problem(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Color(\.red))
    }

    private func toggle(_ title: String, on: Bool, set: @escaping (Bool) -> Void) -> some View {
        SwitchButton(title: title, on: on) { set(!on) }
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
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(Color(on ? \.mantle : \.subtext)).frame(width: 16, height: 16).padding(3)
                }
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
        .buttonStyle(.plain).focusable(false).disabled(!enabled).opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(label)
    }
}
