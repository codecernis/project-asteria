import AppKit
import PlayerCore

/// The reader screen: keys and frames in, what the views show out.
extension AppModel {
    func frame(_ shownAt: Double, _ length: Double) {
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
        default: break
        }
    }

    /// The key-up goes to another app if focus leaves mid-hold.
    func focusLost() { keyUp(.space) }

    func refresh(at now: Double = CACurrentMediaTime()) {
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
