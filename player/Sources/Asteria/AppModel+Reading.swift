import AppKit
import PlayerCore

/// The reader screen: keys and frames in, what the views show out.
extension AppModel {
    func frame(_ shownAt: Double, _ length: Double) {
        guard let reader else { return }
        if reader.tick(shownAt, frame: length) {
            onAdvance?(shownAt)
            // Reading stopped short of the end: the next chapter couldn't be loaded.
            if !reader.playing, !reader.atEnd, reader.stop == nil { chapterLost() }
            refresh(at: shownAt)
            if !reader.playing { save() }
            if shownAt - savedAt > 5 { save() }
        } else if reader.token.tag == .card {
            refreshCard(at: shownAt)
        } else if wordView.blank, !reader.blank(at: shownAt) {
            wordView.blank = false
            wordView.flush()
        }
    }

    /// Returns false for keys this screen doesn't use.
    func keyDown(_ key: Key, isRepeat: Bool) -> Bool {
        let now = CACurrentMediaTime()
        guard let reader else { return libraryKey(key) }
        reader.touched(now)
        return readerKeyDown(key, isRepeat: isRepeat, reader, now)
    }

    static let chapterLostMessage = "Couldn't read that chapter. Check that your library folder is still there."

    /// A chapter file that can't be read, most likely because the folder went away: say so instead of stopping silently.
    func chapterLost() { problem = Self.chapterLostMessage }

    /// Saves at once, book open or not, and leaves every reading place as it was.
    func toggleMinimap() {
        minimapVisible.toggle()
        progress.minimapHidden = !minimapVisible
        write()
    }

    /// A click or drag on the strip: jump there (which pauses) and show it.
    func pick(_ token: Int) {
        guard let reader else { return }
        reader.jump(to: token)
        refresh()
    }

    /// The pick paused the reader, so this is a place worth keeping.
    func releaseMap() { save() }

    func keyUp(_ key: Key) {
        guard let reader else { return }
        switch key {
        case .space:
            let now = CACurrentMediaTime()
            reader.spaceUp(now)
            refresh(at: now)
        case .wordBack, .wordForward: save()
        case .minimap: mapUp()
        default: break
        }
    }

    /// Lost focus pauses reading, ends any hold and saves; nothing resumes by itself.
    func focusLost() {
        guard !ignoresFocus, let reader else { return }
        mapTimer?.invalidate()
        mapTimer = nil
        closeZoom(resume: false)
        reader.pause()
        refresh()
        save()
    }

    func refresh(at now: Double = CACurrentMediaTime()) {
        guard let reader else { return }
        wordView.token = reader.token
        wordView.blank = reader.blank(at: now)
        wordView.running = reader.playing
        wordView.flush()
        if mapChapter != reader.chapterIndex {
            minimapView.show(reader.chapter, current: reader.index)
            mapChapter = reader.chapterIndex
        } else {
            minimapView.current = reader.index
        }
        // A window that waits for Space could wait all night.
        keepAwake(reader.playing && !reader.waiting)
        if reader.playing, !playing { NSCursor.setHiddenUntilMouseMoves(true) }
        set(\.token, reader.token)
        set(\.finished, reader.atEnd)
        set(\.wpm, reader.wpm)
        set(\.slowed, reader.slowed)
        set(\.chapterTitle, reader.chapter.title)
        set(\.chapterFraction, reader.chapterFraction)
        set(\.timeLeft, Self.describe(reader.secondsLeftInChapter))
        set(\.playing, reader.playing)
        set(\.peek, reader.playing ? nil : Peek.text(reader))
        set(\.stop, reader.stop)
        set(\.canGoBack, reader.canGoBack)
        set(\.waiting, reader.waiting)
        if !reader.playing { set(\.bookPlace, BookPlace(reader)) }
        if reader.token.tag == .card { refreshCard(at: now) }
    }

    /// Lights the speed label up for a moment: dimmed, the change was hard to see.
    func flashSpeed() {
        speedTimer?.invalidate()
        speedChanged = true
        speedTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.speedChanged = false }
        }
    }

    /// Reading needs no key presses, so the Mac would think nobody's there.
    func keepAwake(_ on: Bool) {
        if on, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Reading")
        } else if !on, let token = awake {
            ProcessInfo.processInfo.endActivity(token)
            awake = nil
        }
    }

    func refreshCard(at now: Double) {
        guard let reader else { return }
        let left = reader.cardRemaining(at: now)
        set(\.cardFraction, left.fraction)
        set(\.cardSeconds, Int(left.seconds.rounded(.up)))
        set(\.holding, reader.holding)
    }

    /// Skip writes that change nothing, so views only redraw when they must.
    func set<T: Equatable>(_ path: ReferenceWritableKeyPath<AppModel, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    /// The screen went dark, so nobody's reading.
    func screenSlept() {
        guard let reader, reader.playing else { return }
        reader.pause()
        refresh()
        save()
    }

    static func describe(_ seconds: Double) -> String {
        seconds < 60 ? "Under a minute left in chapter" : "\(Int((seconds / 60).rounded())) min left in chapter"
    }
}

/// Where the reader is in the whole book.
struct BookPlace: Equatable {
    var chapter = 0
    var of = 0
    var fraction = 0.0
    var seconds = 0.0

    init() {}
    init(_ reader: Reader) {
        (chapter, of) = (reader.chapterIndex + 1, reader.book.chapters.count)
        (fraction, seconds) = (reader.bookFraction, reader.secondsLeftInBook)
    }

    var percent: String { fraction.formatted(.percent.precision(.fractionLength(1))) }
    var left: String {
        let minutes = seconds / 60
        if minutes < 60 { return "\(max(Int(minutes.rounded()), 1)) min left" }
        let hours = minutes / 60
        return "about \(hours < 10 ? hours.formatted(.number.precision(.fractionLength(0...1))) : "\(Int(hours.rounded()))") h left"
    }
    var short: String { "\(chapter) of \(of)  ·  \(percent)" }
    var long: String { "Chapter \(chapter) of \(of)  ·  \(percent)" + (fraction < 1 ? "  ·  \(left)" : "") }
}
