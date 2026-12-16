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
    /// Dimmed while reading so it doesn't pull the eye.
    var minimapOpacity: Double { playing ? 0.4 : 1 }

    @ObservationIgnored let library: Library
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
    @ObservationIgnored let chapters = ChapterCache()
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
        settings = library.settings()
        wordView.textScale = settings.textScale
        reload()
        wordView.onFrame = { [unowned self] in frame($0, $1) }
        minimapView.onPick = { [unowned self] in pick($0) }
        minimapView.onRelease = { [unowned self] in releaseMap() }
        zoomView.onPick = { [unowned self] in zoomPick($0) }
    }

    // MARK: Library

    /// Most recently read first, then by title.
    func reload() {
        let current = books.indices.contains(selected) ? books[selected].id : nil
        books = library.books().enumerated().sorted { a, b in
            let (x, y) = (progress.places[a.element.id]?.updated, progress.places[b.element.id]?.updated)
            if x != y { return (x ?? .distantPast) > (y ?? .distantPast) }
            return a.offset < b.offset
        }.map(\.element)
        selected = books.firstIndex { $0.id == current } ?? 0
    }

    /// So a self-test can time a chapter that wasn't loaded ahead.
    func forgetChaptersForTest() {
        if let book = reader?.book { chapters.start(library: library, book: book) }
    }

    func fraction(of book: BookInfo) -> Double { progress.places[book.id]?.fraction ?? 0 }

    func open(_ book: BookInfo) {
        let cache = chapters
        cache.start(library: library, book: book)
        let place = progress.places[book.id]
        let wpm = place?.wpm ?? (place != nil ? progress.wpm : settings.defaultWpm ?? progress.wpm)
        guard let reader = Reader(book: book, at: place?.position, wpm: wpm, load: cache.load)
        else {
            problem = "Couldn't open \(book.title). Import it again with kyle-cli book import."
            return
        }
        problem = nil
        reader.rampEnabled = settings.rampUp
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
        settings = next
        do {
            try library.save(settings)
        } catch {
            problem = "Couldn't save your settings: \(error.localizedDescription)"
        }
        wordView.textScale = settings.textScale
        reader?.rampEnabled = settings.rampUp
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
