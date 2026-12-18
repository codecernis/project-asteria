import AppKit
import PlayerCore

/// The watched folder: starting and stopping the `Watcher`, and picking its folder.
extension AppModel {
    /// Replaces any watcher with one for the saved folder, or none if it's off. `adopt` is for a
    /// folder just switched on or chosen: what's in it already isn't new. At launch it isn't, so
    /// files that arrived while the app was closed are picked up.
    func startWatching(adopt: Bool) {
        watcher?.stop()
        watcher = nil
        watchMissing = false
        guard settings.watching, let path = settings.watchFolder else { return }
        let watcher = Watcher(
            folder: URL(filePath: path, directoryHint: .isDirectory), seen: settings.seen,
            onNew: { [unowned self] in importer.add($0, watched: true) },
            onSeen: { [unowned self] _ in saveSeen() })
        importer.onJobs = { [unowned self] in saveSeen() }
        // A missing or read-only library would only turn each file into a failed row.
        watcher.canHandOver = { [unowned self] in library.access == .ready }
        watcher.onFolder = { [unowned self] in watchMissing = !$0 }
        self.watcher = watcher
        watcher.start(adopt: adopt)
    }

    /// Saves what the watcher has seen, less the files still being imported or asked about:
    /// quitting now has to find those again at the next launch.
    func saveSeen() {
        guard let watcher else { return }
        let open = Set(importer.jobs.filter { $0.unfinished && $0.file.deletingLastPathComponent().path == watcher.folder.path }
            .map(\.file.lastPathComponent))
        let seen = watcher.seen.filter { !open.contains($0.key) }
        change { $0.seen = seen }
    }

    /// The switch. With no folder yet, asks for one and switches on only if it gets one.
    func setWatching(_ on: Bool, in window: NSWindow? = nil) {
        watchProblem = nil
        if on, settings.watchFolder == nil {
            chooseWatchedFolder(in: window, enabling: true)
        } else {
            change { $0.watching = on }
        }
    }

    func chooseWatchedFolder(in window: NSWindow? = nil, enabling: Bool = false) {
        guard chooser == nil, let window = window ?? settingsWindow ?? mainWindow else { return }
        let panel = makePanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Watch folder"
        panel.message = "Choose the folder to watch for new EPUBs."
        chooser = panel
        panel.beginSheetModal(for: window) { [self] result in
            chooser = nil
            if result == .OK, let url = panel.urls.first { useWatchedFolder(url, enabling: enabling) }
        }
    }

    /// Not the library folder or inside it: its own new packs would be picked up as books.
    func useWatchedFolder(_ url: URL, enabling: Bool = false) {
        if Library.isInside(url, library.booksFolder) {
            watchProblem = "That's your library folder. Choose another one."
            return
        }
        watchProblem = nil
        // `seen` belongs to the old folder; the new one is adopted when the watcher starts.
        change {
            if $0.watchFolder != url.path { $0.seen = [:] }
            $0.watchFolder = url.path
            if enabling { $0.watching = true }
        }
    }
}
