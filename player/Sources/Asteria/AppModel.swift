import AppKit
import Observation
import PlayerCore

/// What the screens show. Reading logic lives in `Reader`; this passes it
/// keys and frames, and copies out what the views need.
@Observable
final class AppModel {
    enum Screen { case library, reader }

    var screen = Screen.library
    var books: [BookInfo] = []
    var progress = Library.Progress()
    var problem: String?
    var selected = 0
    /// Whether the books folder is there and writable; the library screen says what's wrong.
    var access = Library.Access.ready
    /// A file is being dragged over the window.
    var dropping = false

    var token: Token?
    var playing = false
    var finished = false
    var wpm = 300
    var chapterTitle = ""
    var chapterFraction = 0.0
    var timeLeft = ""
    var cardFraction = 1.0
    var cardSeconds = 0
    var holding = false
    /// Fullest first; the view shows the first that fits.
    var peek: [AttributedString]?
    var minimapVisible = true
    /// Space is down on words: half speed, and the label says so.
    var slowed = false
    var zoomVisible = false
    var chapterListVisible = false
    var chapterQuery = ""
    /// Chapter indices the query finds, best first, and which row is picked.
    var chapterMatches: [Int] = []
    var chapterSelected = 0
    /// Saved in `settings.json`; change it through `change`.
    private(set) var settings = Settings()
    /// Where the books are, for the settings window; `library` itself isn't observed.
    var libraryFolder: URL
    /// The watched folder can't be read.
    var watchMissing = false
    /// Why the folder just picked was refused.
    var watchProblem: String?
    /// Dimmed while reading so it doesn't pull the eye.
    var minimapOpacity: Double { playing ? (settings.wordOnly ? 0 : 0.4) : 1 }
    /// The title and the line at the bottom, likewise.
    var chromeOpacity: Double { playing ? (settings.wordOnly ? 0 : 0.45) : 1 }
    /// Where this is in the whole book, for the paused view.
    var bookPlace = BookPlace()
    var stop: Reader.Stop?
    var canGoBack = false
    /// A status window that stays until Space.
    var waiting = false
    /// The speed just changed: its label brightens for a moment.
    var speedChanged = false
    @ObservationIgnored var speedTimer: Timer?
    /// The cover under the pointer.
    var hovered: Int?
    /// The picked ring slides to its next cover, unless that's at the other end of another row.
    @ObservationIgnored var ringGlides = true
    @ObservationIgnored weak var grid: ClickArea.ClickView?
    @ObservationIgnored let flight = CoverFlight()
    var settingsTab = SettingsTab.reading

    @ObservationIgnored var library: Library
    @ObservationIgnored let wordView = WordView()
    @ObservationIgnored let minimapView = MinimapView()
    /// The chapter the strip was last given, so `refresh` only rebuilds it on a change.
    @ObservationIgnored var mapChapter: Int?
    @ObservationIgnored let zoomView = ZoomView()
    @ObservationIgnored var zoomSize = CGSize.zero
    /// Selftests set this so the Mac's own focus changes can't spoil a run.
    @ObservationIgnored var ignoresFocus = false
    /// Armed by `m` going down; if it fires the key is a hold.
    @ObservationIgnored var mapTimer: Timer?
    @ObservationIgnored var zoomResumes = false
    @ObservationIgnored var zoomClicked = false
    @ObservationIgnored var reader: Reader?
    @ObservationIgnored var watcher: Watcher?
    @ObservationIgnored var settingsWindow: NSWindow?
    @ObservationIgnored let chapters = ChapterCache()
    let importer = Importer()
    @ObservationIgnored let covers = CoverStore()
    /// Cells per row in the grid, for the arrow keys.
    @ObservationIgnored var columns = 1
    /// The open panel or sheet, so a self-test can look at it and close it.
    @ObservationIgnored var chooser: NSOpenPanel?
    @ObservationIgnored var sheet: NSAlert?
    @ObservationIgnored var fileActions: FileActions?
    /// Where the last deleted book went, for a self-test to find and put back.
    @ObservationIgnored var trashed: URL?
    /// A self-test swaps in a panel that answers without a person.
    @ObservationIgnored var makePanel: () -> NSOpenPanel = { NSOpenPanel() }
    @ObservationIgnored var savedAt = 0.0
    @ObservationIgnored var awake: NSObjectProtocol?
    var keepingAwake: Bool { awake != nil }
    /// Self-tests listen here: the token left, and when the next one is shown.
    @ObservationIgnored var onAdvance: ((_ shownAt: Double) -> Void)?

    init(library: Library) {
        self.library = library
        importer.home = library.root
        libraryFolder = library.booksFolder
        let places = self.library.openProgress()
        progress = places.value
        wpm = progress.wpm
        minimapVisible = !(progress.minimapHidden ?? false)
        let choices = self.library.openSettings()
        settings = choices.value
        dress()
        reload()
        let problems = [places.problem, choices.problem].compactMap(\.self)
        problem = problems.isEmpty ? nil : problems.joined(separator: "\n")
        wordView.onFrame = { [unowned self] in frame($0, $1) }
        minimapView.onPick = { [unowned self] in pick($0) }
        minimapView.onRelease = { [unowned self] in releaseMap() }
        zoomView.onPick = { [unowned self] in zoomPick($0) }
    }

    /// So a self-test can time a chapter that wasn't loaded ahead.
    func forgetChaptersForTest() {
        if let book = reader?.book { chapters.start(library: library, book: book) }
    }

    func open(_ book: BookInfo) {
        let cache = chapters
        cache.start(library: library, book: book)
        let place = progress.places[book.id]
        let wpm = place?.wpm ?? (place != nil ? progress.wpm : settings.defaultWpm ?? progress.wpm)
        guard let reader = Reader(book: book, at: place?.position, wpm: wpm, load: cache.load)
        else {
            problem = "Couldn't open \(book.title). Import it again."
            return
        }
        problem = nil
        tune(reader)
        // The open book may have just been replaced: the map, zoom and chapter list would still be the old one's.
        endOverlays()
        mapChapter = nil
        self.reader = reader
        screen = .reader
        refresh()
    }

    func close() {
        endOverlays()
        save()
        reader = nil
        wordView.running = false
        wordView.token = nil
        minimapView.show(nil, current: 0)
        mapChapter = nil
        keepAwake(false)
        screen = .library
        reload()
        selected = 0  // the book just closed, now the most recent
    }

    func save() {
        guard let reader else { return }
        savedAt = CACurrentMediaTime()
        progress.places[reader.book.id] = .init(
            position: reader.position, fraction: reader.bookFraction, updated: .now, wpm: reader.wpm)
        write()
    }

    /// Edit the settings, save them and put them to use.
    func change(_ edit: (inout Settings) -> Void) {
        var next = settings
        edit(&next)
        guard next != settings else { return }
        let before = settings
        settings = next
        do {
            try library.save(settings)
        } catch {
            problem = "Couldn't save your settings: \(error.localizedDescription)"
        }
        dress(from: before)
        if let reader {
            tune(reader)
            refresh()
        }
        // `seen` changes all the time; only a new folder or the switch starts the watcher afresh.
        if next.watching != before.watching || next.watchFolder != before.watchFolder { startWatching(adopt: true) }
    }

    /// The reading choices, for the book that's open.
    private func tune(_ reader: Reader) {
        reader.rampEnabled = settings.rampUp
        reader.pacing = Pacing(pauses: settings.pauses, cards: settings.cards)
        reader.stopsAtChapterEnd = settings.stopsAtChapterEnd
        reader.idleSeconds = settings.idleMinutes > 0 ? Double(settings.idleMinutes) * 60 : nil
    }

    /// Puts the looks on: colours, typeface, size and guides. Everything drawn by hand is drawn again.
    private func dress(from before: Settings? = nil) {
        wordView.textScale = settings.textScale
        wordView.guides = settings.guides
        guard before?.theme != settings.theme || before?.font != settings.font else { return }
        Theme.palette = Palette.named(settings.theme)
        Theme.face = settings.font
        wordView.needsDisplay = true
        minimapView.restyle()
        zoomView.needsDisplay = true
        for window in [mainWindow, settingsWindow].compactMap(\.self) {
            window.appearance = Theme.appearance
            window.backgroundColor = Theme.base
        }
    }

    func write() {
        do {
            try library.save(progress)
        } catch {
            problem = "Couldn't save your place: \(error.localizedDescription)"
        }
    }
}

/// Keeps the current and next chapters ready, so turning to a new chapter
/// doesn't cost a frame.
final class ChapterCache {
    private var ready: [Int: Chapter] = [:]
    private var book: BookInfo?
    private var library: Library?
    /// Goes up with each `start`, so a chapter still loading from a replaced pack is thrown away.
    private var generation = 0

    func start(library: Library, book: BookInfo) {
        self.library = library
        self.book = book
        generation += 1
        ready = [:]
    }

    func load(_ index: Int) -> Chapter? {
        guard let library, let book else { return nil }
        let chapter = ready[index] ?? (try? library.chapter(index, of: book))
        ready = ready.filter { abs($0.key - index) <= 1 }
        ready[index] = chapter
        let next = index + 1
        if ready[next] == nil, book.chapters.indices.contains(next) {
            let asked = generation
            Task {
                let loaded = await Task.detached { try? library.chapter(next, of: book) }.value
                if generation == asked, let loaded { ready[next] = loaded }
            }
        }
        return chapter
    }
}
