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
    var peek: AttributedString?
    var minimapVisible = true
    /// Dimmed while reading so it doesn't pull the eye.
    var minimapOpacity: Double { playing ? 0.4 : 1 }

    @ObservationIgnored var library: Library
    @ObservationIgnored let wordView = WordView()
    @ObservationIgnored let minimapView = MinimapView()
    /// The chapter the strip was last given, so `refresh` only rebuilds it on a change.
    @ObservationIgnored var mapChapter: Int?
    @ObservationIgnored var reader: Reader?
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
        progress = library.loadProgress()
        wpm = progress.wpm
        minimapVisible = !(progress.minimapHidden ?? false)
        reload()
        wordView.onFrame = { [unowned self] in frame($0, $1) }
        minimapView.onPick = { [unowned self] in pick($0) }
        minimapView.onRelease = { [unowned self] in releaseMap() }
    }

    /// So a self-test can time a chapter that wasn't loaded ahead.
    func forgetChaptersForTest() {
        if let book = reader?.book { chapters.start(library: library, book: book) }
    }

    func open(_ book: BookInfo) {
        let cache = chapters
        cache.start(library: library, book: book)
        guard let reader = Reader(book: book, at: progress.places[book.id]?.position, wpm: progress.wpm, load: cache.load)
        else {
            problem = "Couldn't open \(book.title). Import it again with kyle-cli book import."
            return
        }
        problem = nil
        self.reader = reader
        screen = .reader
        refresh()
    }

    func close() {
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
        progress.wpm = reader.wpm
        progress.places[reader.book.id] = .init(position: reader.position, fraction: reader.bookFraction, updated: .now)
        write()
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

    func start(library: Library, book: BookInfo) {
        self.library = library
        self.book = book
        ready = [:]
    }

    func load(_ index: Int) -> Chapter? {
        guard let library, let book else { return nil }
        let chapter = ready[index] ?? (try? library.chapter(index, of: book))
        ready = ready.filter { abs($0.key - index) <= 1 }
        ready[index] = chapter
        let next = index + 1
        if ready[next] == nil, book.chapters.indices.contains(next) {
            Task {
                let loaded = await Task.detached { try? library.chapter(next, of: book) }.value
                if self.book?.id == book.id, let loaded { ready[next] = loaded }
            }
        }
        return chapter
    }
}
