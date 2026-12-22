import AppKit
import PlayerCore

/// The reader screen: keys and frames in, what the views show out.
extension AppModel {
    func frame(_ shownAt: Double, _ length: Double) {
        guard let reader else { return }
        if reader.tick(shownAt, frame: length) {
            onAdvance?(shownAt)
            // Reading stopped short of the end: the next chapter couldn't be loaded.
            if !reader.playing, !reader.atEnd { chapterLost() }
            refresh(at: shownAt)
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
        keepAwake(reader.playing)
        set(\.token, reader.token)
        set(\.finished, reader.atEnd)
        set(\.wpm, reader.wpm)
        set(\.slowed, reader.slowed)
        set(\.chapterTitle, reader.chapter.title)
        set(\.chapterFraction, reader.chapterFraction)
        set(\.timeLeft, Self.describe(reader.secondsLeftInChapter))
        set(\.playing, reader.playing)
        set(\.peek, reader.playing ? nil : Peek.text(reader))
        if reader.token.tag == .card { refreshCard(at: now) }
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

    static func describe(_ seconds: Double) -> String {
        seconds < 60 ? "Under a minute left in chapter" : "\(Int((seconds / 60).rounded())) min left in chapter"
    }
}
