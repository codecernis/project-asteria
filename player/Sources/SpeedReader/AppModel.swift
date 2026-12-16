import AppKit
import Observation
import PlayerCore

/// What the screens show. Reading logic lives in `Reader`; this passes it
/// keys and frames, and copies out what the views need.
@Observable
final class AppModel {
    enum Screen { case library, reader }

    private(set) var screen = Screen.library
    private(set) var books: [BookInfo] = []
    private(set) var progress = Library.Progress()
    private(set) var problem: String?
    var selected = 0

    private(set) var token: Token?
    private(set) var playing = false
    private(set) var finished = false
    private(set) var wpm = 300
    private(set) var chapterTitle = ""
    private(set) var chapterFraction = 0.0
    private(set) var timeLeft = ""
    private(set) var cardFraction = 1.0
    private(set) var cardSeconds = 0
    private(set) var holding = false
    private(set) var peek: AttributedString?
    private(set) var minimapVisible = true
    /// Dimmed while reading so it doesn't pull the eye.
    var minimapOpacity: Double { playing ? 0.4 : 1 }

    @ObservationIgnored let library: Library
    @ObservationIgnored let wordView = WordView()
    @ObservationIgnored let minimapView = MinimapView()
    /// The chapter the strip was last given, so `refresh` only rebuilds it on a change.
    @ObservationIgnored private var mapChapter: Int?
    @ObservationIgnored private(set) var reader: Reader?
    @ObservationIgnored private let chapters = ChapterCache()
    @ObservationIgnored private var savedAt = 0.0
    @ObservationIgnored private var awake: NSObjectProtocol?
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

    private func write() {
        do {
            try library.save(progress)
        } catch {
            problem = "Couldn't save your place: \(error.localizedDescription)"
        }
    }

    // MARK: Reading

    private func frame(_ shownAt: Double, _ length: Double) {
        guard let reader else { return }
        if reader.tick(shownAt, frame: length) {
            onAdvance?(shownAt)
            refresh(at: shownAt)
            if shownAt - savedAt > 5 { save() }
        } else if reader.token.tag == .card {
            refreshCard(at: shownAt)
        }
    }

    /// Returns false for keys this screen doesn't use.
    func keyDown(_ key: Key, isRepeat: Bool) -> Bool {
        let now = CACurrentMediaTime()
        guard let reader else {
            switch key {
            case .up: selected = max(selected - 1, 0)
            case .down: selected = max(min(selected + 1, books.count - 1), 0)
            case .enter, .space:
                if books.indices.contains(selected), !isRepeat { open(books[selected]) }
            default: return false
            }
            return true
        }
        switch key {
        case .space: if !isRepeat { reader.spaceDown(now) }
        case .left: reader.rewind(now)
        case .up: reader.changeSpeed(by: Reader.step, now)
        case .down: reader.changeSpeed(by: -Reader.step, now)
        case .previousChapter: reader.jumpChapter(by: -1, now)
        case .nextChapter: reader.jumpChapter(by: 1, now)
        case .wordBack: reader.step(by: -1)
        case .wordForward: reader.step(by: 1)
        case .minimap:
            if !isRepeat { toggleMinimap() }
            return true
        case .escape:
            close()
            return true
        case .enter: return false
        }
        refresh(at: now)
        // A held j or k would write the file on every repeat; keyUp saves instead.
        if !reader.playing, !isRepeat { save() }
        return true
    }

    /// Saves at once, book open or not, and leaves every reading place as it was.
    func toggleMinimap() {
        minimapVisible.toggle()
        progress.minimapHidden = !minimapVisible
        write()
    }

    /// A click or drag on the strip: jump there (which pauses) and show it.
    private func pick(_ token: Int) {
        guard let reader else { return }
        reader.jump(to: token)
        refresh()
    }

    /// The pick paused the reader, so this is a place worth keeping.
    private func releaseMap() { save() }

    func keyUp(_ key: Key) {
        guard let reader else { return }
        switch key {
        case .space:
            let now = CACurrentMediaTime()
            reader.spaceUp(now)
            refresh(at: now)
        case .wordBack, .wordForward: save()
        default: break
        }
    }

    /// The key-up goes to another app if focus leaves mid-hold.
    func focusLost() { keyUp(.space) }

    private func refresh(at now: Double = CACurrentMediaTime()) {
        guard let reader else { return }
        wordView.token = reader.token
        wordView.running = reader.playing
        wordView.flush()
        if mapChapter != reader.chapterIndex {
            minimapView.show(reader.chapter, current: reader.index)
            mapChapter = reader.chapterIndex
        } else {
            minimapView.current = reader.index
        }
        keepAwake(reader.playing)
        set(\.token, reader.token)
        set(\.finished, reader.atEnd)
        set(\.wpm, reader.wpm)
        set(\.chapterTitle, reader.chapter.title)
        set(\.chapterFraction, reader.chapterFraction)
        set(\.timeLeft, Self.describe(reader.secondsLeftInChapter))
        set(\.playing, reader.playing)
        set(\.peek, reader.playing ? nil : Peek.text(reader))
        if reader.token.tag == .card { refreshCard(at: now) }
    }

    /// Reading needs no key presses, so the Mac would think nobody's there.
    private func keepAwake(_ on: Bool) {
        if on, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Reading")
        } else if !on, let token = awake {
            ProcessInfo.processInfo.endActivity(token)
            awake = nil
        }
    }

    private func refreshCard(at now: Double) {
        guard let reader else { return }
        let left = reader.cardRemaining(at: now)
        set(\.cardFraction, left.fraction)
        set(\.cardSeconds, Int(left.seconds.rounded(.up)))
        set(\.holding, reader.holding)
    }

    /// Skip writes that change nothing, so views only redraw when they must.
    private func set<T: Equatable>(_ path: ReferenceWritableKeyPath<AppModel, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    static func describe(_ seconds: Double) -> String {
        seconds < 60 ? "Under a minute left in chapter" : "\(Int((seconds / 60).rounded())) min left in chapter"
    }
}

enum Key {
    case space, left, up, down, previousChapter, nextChapter, wordBack, wordForward, minimap, escape, enter

    init?(_ event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return nil }
        switch (event.keyCode, event.charactersIgnoringModifiers?.lowercased()) {
        case (49, _): self = .space
        case (123, _): self = .left
        case (126, _): self = .up
        case (125, _): self = .down
        case (53, _): self = .escape
        case (36, _), (76, _): self = .enter
        case (_, "h"): self = .previousChapter
        case (_, "l"): self = .nextChapter
        case (_, "j"): self = .wordBack
        case (_, "k"): self = .wordForward
        case (_, "m"): self = .minimap
        default: return nil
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

/// The paragraph around the current word, for the paused view.
enum Peek {
    /// Enough to fill the space without overflowing it.
    static let reach = 55

    static func text(_ reader: Reader) -> AttributedString {
        let chapter = reader.chapter
        var at = reader.index
        while at > 0, chapter.tokens[at].tag == .pause { at -= 1 }
        let here = chapter.range(ofParagraph: chapter.tokens[at].paragraph)
        var out = AttributedString()
        // A one-line paragraph says little, so show its neighbours too.
        if here.count < 25, let before = neighbour(of: chapter.tokens[at].paragraph, by: -1, in: chapter) {
            out += words(suffix(before, 30), of: before, in: chapter, current: nil) + AttributedString("\n\n")
        }
        let shown = max(here.lowerBound, at - reach)..<min(here.upperBound, at + reach)
        out += words(shown, of: here, in: chapter, current: at)
        if here.count < 25, let after = neighbour(of: chapter.tokens[at].paragraph, by: 1, in: chapter) {
            out += AttributedString("\n\n") + words(prefix(after, 30), of: after, in: chapter, current: nil)
        }
        return out
    }

    private static func suffix(_ r: Range<Int>, _ n: Int) -> Range<Int> { max(r.lowerBound, r.upperBound - n)..<r.upperBound }
    private static func prefix(_ r: Range<Int>, _ n: Int) -> Range<Int> { r.lowerBound..<min(r.upperBound, r.lowerBound + n) }

    private static func neighbour(of p: Int, by step: Int, in chapter: Chapter) -> Range<Int>? {
        var q = p + step
        while chapter.paragraphs.indices.contains(q) {
            let range = chapter.range(ofParagraph: q)
            let tag = chapter.tokens[range.lowerBound].tag
            if tag == .card || tag == .title { return nil }
            if tag != .pause { return range }
            q += step
        }
        return nil
    }

    private static func words(_ shown: Range<Int>, of whole: Range<Int>, in chapter: Chapter, current: Int?) -> AttributedString {
        var out = AttributedString(shown.lowerBound > whole.lowerBound ? "… " : "")
        out.foregroundColor = .init(\.overlay)
        for i in shown {
            let token = chapter.tokens[i]
            var word = AttributedString(token.text)
            word.foregroundColor = current == nil ? .init(\.overlay) : .init(\.subtext)
            if i == current {
                word.foregroundColor = .init(\.text)
                word.backgroundColor = .init(\.red).opacity(0.3)
            }
            out += word
            if !token.glue, i + 1 < shown.upperBound { out += AttributedString(" ") }
        }
        if shown.upperBound < whole.upperBound {
            var more = AttributedString(" …")
            more.foregroundColor = .init(\.overlay)
            out += more
        }
        return out
    }
}
