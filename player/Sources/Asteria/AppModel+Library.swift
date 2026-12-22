import AppKit
import PlayerCore
import UniformTypeIdentifiers

/// The library screen: the grid, imports, deleting, resetting, and where the books live.
extension AppModel {
    /// Most recently read first, then by title.
    func reload() {
        if problem == Self.chapterLostMessage { problem = nil }
        access = library.access
        let current = books.indices.contains(selected) ? books[selected].id : nil
        books = library.books().enumerated().sorted { a, b in
            let (x, y) = (progress.places[a.element.id]?.updated, progress.places[b.element.id]?.updated)
            if x != y { return (x ?? .distantPast) > (y ?? .distantPast) }
            return a.offset < b.offset
        }.map(\.element)
        selected = books.firstIndex { $0.id == current } ?? 0
        covers.load(books.map { ($0.id, library.packFolder(of: $0.id).appending(path: "cover.jpg")) })
    }

    func fraction(of book: BookInfo) -> Double { progress.places[book.id]?.fraction ?? 0 }

    /// Wires the importer and clears leftovers of an import that died. Called once, at launch.
    func startLibrary() {
        importer.onDone = { [unowned self] in imported($0) }
        startWatching(adopt: false)
        // Tidying can bring back a book whose import died halfway through the swap.
        Task {
            await importer.tidy()
            if reader == nil { reload() }
        }
    }

    var mainWindow: NSWindow? { NSApp.windows.first { $0.contentView is DropView } }
    var sheetIsUp: Bool { mainWindow?.attachedSheet != nil }

    /// The book Delete and ⌘⌫ mean: the open one, else the selected one.
    var targetBook: BookInfo? {
        reader?.book ?? (screen == .library && books.indices.contains(selected) ? books[selected] : nil)
    }

    // MARK: Keys

    /// Returns false for keys the grid doesn't use. A sheet gets its own keys.
    func libraryKey(_ key: Key) -> Bool {
        guard !sheetIsUp, !books.isEmpty else { return false }
        let last = books.count - 1
        hovered = nil
        // From the end of one row to the start of the next is no slide.
        let row = selected / columns
        ringGlides = true
        switch key {
        case .left, .right:
            let next = min(max(selected + (key == .right ? 1 : -1), 0), last)
            ringGlides = next / columns == row
            selected = next
        case .up: selected = selected >= columns ? selected - columns : selected
        case .down:
            // A short last row is still reached from above.
            if selected + columns <= last { selected += columns } else if selected / columns < last / columns { selected = last }
        case .enter, .space: openFromGrid(selected)
        default: return false
        }
        return true
    }

    // MARK: Import

    /// ⌘O and the Import button.
    func chooseBooks() {
        guard screen == .library, access == .ready, chooser == nil, let window = mainWindow else { return }
        let panel = makePanel()
        panel.allowedContentTypes = [.epub]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choose EPUB files to add to your library."
        panel.prompt = "Import"
        chooser = panel
        panel.beginSheetModal(for: window) { [self] result in
            chooser = nil
            if result == .OK { importer.add(panel.urls) }
        }
    }

    /// A sheet on `window`, the settings one when that's where it was asked for.
    func chooseLibraryFolder(in window: NSWindow? = nil) {
        guard chooser == nil, let window = window ?? mainWindow else { return }
        let panel = makePanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Use folder"
        panel.message = "Choose the folder that holds your books."
        chooser = panel
        panel.beginSheetModal(for: window) { [self] result in
            chooser = nil
            if result == .OK { useLibraryFolder(panel.urls.first) }
        }
    }

    /// Points the app at a folder and moves nothing; nil goes back to the default.
    /// An open book is closed first, which saves its place: it lives in the old folder.
    func useLibraryFolder(_ url: URL?) {
        if reader != nil { close() }
        // Imports under way start again, so their books land in the new folder.
        importer.restart()
        // The default folder is stored as no choice, so it follows the home if that moves.
        let same = url.map { Library.isInside($0, library.defaultFolder) && Library.isInside(library.defaultFolder, $0) } ?? false
        let url = same ? nil : url
        defer { libraryFolder = library.booksFolder }
        do {
            try library.setBooksFolder(url)
            problem = nil
        } catch {
            problem = "Couldn't use that folder: \(error.localizedDescription)"
        }
        selected = 0
        reload()
    }

    /// A pack landed. If that book is open, carry on from where the reader is, not
    /// from the last save: the reader's own position is the newer one.
    func imported(_ id: String) {
        let open = reader?.book.id == id
        // Reading another book: listing the library now could hold up a word, and closing the book does it anyway.
        if reader != nil, !open { return }
        let wasPlaying = reader?.playing ?? false
        if open { save() }
        reload()
        guard open, let book = books.first(where: { $0.id == id }) else { return }
        self.open(book)
        if wasPlaying, let reader {
            reader.play(CACurrentMediaTime())
            refresh()
        }
    }

    /// Re-import from the original; with no original in reach, ask for the file.
    func reimport(_ book: BookInfo) {
        if let source = book.source, FileManager.default.fileExists(atPath: source) {
            importer.add([URL(filePath: source)], replacing: true)
        } else {
            chooseBooks()
        }
    }

    // MARK: Delete

    /// Stops that book's imports, closes it if open, then moves its pack to the Trash.
    /// Returns where it went, or nil if it couldn't be moved.
    func delete(_ book: BookInfo) async -> URL? {
        let folder = library.packFolder(of: book.id)
        await importer.stop(book: book.id, source: book.source.map { URL(filePath: $0).resolvingSymlinksInPath().path })
        if reader?.book.id == book.id { close() }
        defer { reload() }
        do {
            trashed = try await Task.detached {
                var landed: NSURL?
                try FileManager.default.trashItem(at: folder, resultingItemURL: &landed)
                return landed as URL?
            }.value
            return trashed
        } catch {
            problem = "Couldn't move \(book.title) to the Trash."
            return nil
        }
    }

    func confirmDelete(_ book: BookInfo) {
        ask(
            "Move “\(book.title)” to the Trash?", detail: "Your EPUB file and your reading place are kept.", yes: "Move to Trash"
        ) { [self] in Task { _ = await delete(book) } }
    }

    // MARK: Reset

    /// The start of the chapter the book is at. The speed and the time last read stay.
    func resetChapter(_ book: BookInfo) {
        guard var place = progress.places[book.id] else { return }
        // Found the way opening the book finds it: a replaced EPUB may have gained or lost chapters.
        let chapter = place.position.resolve(in: book) { try? library.chapter($0, of: book) }?.chapter ?? place.position.chapter
        guard let start = library.start(ofChapter: chapter, of: book) else { return }
        place.position = start.position
        place.fraction = start.fraction
        progress.places[book.id] = place
        write()
    }

    /// Back to the first word, so the grid says New.
    func resetBook(_ book: BookInfo) {
        guard var place = progress.places[book.id], let start = library.start(ofChapter: 0, of: book) else { return }
        place.position = start.position
        place.fraction = 0
        progress.places[book.id] = place
        write()
    }

    func confirmReset(_ book: BookInfo) {
        ask("Go back to the start of “\(book.title)”?", detail: nil, yes: "Reset") { [self] in resetBook(book) }
    }

    // MARK: Sheets

    /// A sheet on the window, so reading isn't interrupted by a pop-up.
    private func ask(_ question: String, detail: String?, yes: String, then: @escaping () -> Void) {
        guard let window = mainWindow, sheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = question
        if let detail { alert.informativeText = detail }
        alert.addButton(withTitle: yes).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        sheet = alert
        alert.beginSheetModal(for: window) { [self] answer in
            sheet = nil
            if answer == .alertFirstButtonReturn { then() }
        }
    }
}
