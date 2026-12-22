import Foundation

/// The reading engine. It never looks at a clock: every call is given the
/// time, so the app drives it from the display link and tests from a loop.
///
/// Each word's deadline is the last deadline plus its own duration, so a late
/// frame never pushes later words back and errors can't add up.
public final class Reader {
    public static let speeds = 100...1000
    public static let step = 25
    /// After a pause, words start 60% slower and ease to full speed.
    public static let rampSeconds = 2.0
    public static let rampExtra = 0.6
    /// Later than this means the Mac slept or stalled: carry on from here
    /// instead of racing to catch up.
    public static let stallSeconds = 0.25
    /// A key press shorter than this is a tap, longer is a hold.
    public static let holdSeconds = 0.25
    /// A word that looks like the one before it starts with a blink this long, or it would seem stuck.
    public static let blinkSeconds = 0.05
    /// After a longer break than this, reading starts the sentence again.
    public static let breakSeconds = 5.0

    public let book: BookInfo
    private let load: (Int) -> Chapter?
    public private(set) var chapterIndex: Int
    public private(set) var chapter: Chapter
    public private(set) var index: Int
    public private(set) var wpm: Int
    public private(set) var playing = false
    /// When the current token is due to be replaced.
    public private(set) var deadline = 0.0
    private var shownAt = 0.0
    private var rampStart = 0.0
    /// Space is down on a card, which waits.
    private var hold: (since: Double, remaining: Double)?
    /// Space went down on a word: half speed until it comes up.
    private var slowSince: Double?
    /// This word looks just like the one it replaced.
    private var repeated = false
    /// The last time seen while playing.
    private var seenAt = 0.0
    /// When reading stopped, if the place hasn't been moved by hand since.
    private var stoppedAt: Double?
    /// Off: words start at full speed after a pause.
    public var rampEnabled = true

    /// Why reading stopped by itself at the start of a chapter.
    public enum Stop: Sendable { case chapterEnd, idle }
    /// Set until reading goes on or the place moves.
    public private(set) var stop: Stop?
    /// Stop before the next chapter instead of reading on.
    public var stopsAtChapterEnd = false
    /// Stop there anyway when nobody has touched anything for this long.
    public var idleSeconds: Double?
    /// The last key or click, and the word on screen then.
    private var touch: (at: Double, place: Place) = (0, Place(chapter: 0, index: 0))

    private struct Place: Equatable { var chapter, index: Int }
    /// Where reading was before the last jump away from it.
    private var back: Place?
    /// This is a place that's been read, not one only passed through on the way to somewhere else.
    private var settled = true
    private var wordsSinceJump = 0
    /// This many words after a jump, it's where you're reading.
    private static let settleWords = 20

    /// The chapter as imported; `chapter` is this with the reader's own timing.
    private var written: Chapter
    /// Takes effect from the next word.
    public var pacing = Pacing() {
        didSet { if pacing != oldValue { chapter = written.paced(pacing) } }
    }

    public init?(book: BookInfo, at position: Position? = nil, wpm: Int = 300, load: @escaping (Int) -> Chapter?) {
        self.book = book
        self.load = load
        self.wpm = min(max(wpm, Self.speeds.lowerBound), Self.speeds.upperBound)
        let place = position?.resolve(in: book, load: load) ?? (0, 0)
        guard let chapter = load(place.chapter) else { return nil }
        written = chapter
        self.chapter = chapter.paced(Pacing())
        chapterIndex = place.chapter
        index = place.token
        // Opened again at a saved place: that's a break too.
        if position != nil { stoppedAt = -.infinity }
    }

    public var token: Token { chapter.tokens[index] }
    public var position: Position { Position(chapter: chapterIndex, in: chapter, token: index) }
    public var holding: Bool { hold != nil }
    public var slowed: Bool { slowSince != nil }
    public var atEnd: Bool { chapterIndex == book.chapters.count - 1 && index == chapter.tokens.count - 1 }

    private var chapterWeight: Double { chapter.weightAfter[0] + chapter.tokens[0].weight }
    public var chapterFraction: Double { 1 - chapter.weightAfter[index] / chapterWeight }
    public var bookFraction: Double { atEnd ? 1 : book.fraction(chapter: chapterIndex, within: chapterFraction) }
    public var secondsLeftInChapter: Double { (chapter.weightAfter[index] + token.weight) * 60 / Double(wpm) }

    /// As the chapters to come were imported: at another pacing it's a little off, like any guess at time.
    public var secondsLeftInBook: Double {
        secondsLeftInChapter + book.chapters.dropFirst(chapterIndex + 1).reduce(0) { $0 + $1.weight } * 60 / Double(wpm)
    }

    /// A status window that stays until Space.
    public var waiting: Bool { pacing.cards == .wait && token.tag == .card }

    public func ramp(at time: Double) -> Double {
        guard rampEnabled else { return 1 }
        let p = min(max((time - rampStart) / Self.rampSeconds, 0), 1)
        return 1 + Self.rampExtra * (1 - p) * (1 - p)
    }

    /// How long the current token stays up if it appears at `time`.
    private func duration(at time: Double) -> Double {
        let base = token.weight * 60 / Double(wpm) * (slowed ? 2 : 1)
        return token.tag == .card ? base : base * ramp(at: time)
    }

    /// How much of a card's time is left, 1 to 0, and in seconds.
    public func cardRemaining(at time: Double) -> (fraction: Double, seconds: Double) {
        if waiting { return (1, 0) }
        let total = max(deadline - shownAt, 0.001)
        let left = playing ? min(max(hold?.remaining ?? deadline - time, 0), total) : token.weight * 60 / Double(wpm)
        return playing ? (left / total, left) : (1, left)
    }

    /// Move on if the current token's time is up. `frame` is the display's
    /// frame length: a word changes on the frame nearest its deadline.
    /// Returns true when the token changed or reading stopped.
    @discardableResult
    public func tick(_ now: Double, frame: Double = 0) -> Bool {
        guard playing else { return false }
        seenAt = now
        guard hold == nil, !waiting else { return false }
        return turn(now, frame: frame)
    }

    private func turn(_ now: Double, frame: Double = 0) -> Bool {
        let before = token
        if now - deadline > Self.stallSeconds { deadline = now }
        var changed = false
        while playing, now + frame / 2 >= deadline {
            let due = deadline
            changed = true
            let from = token.tag
            guard advance(at: due) else {
                pause()
                break
            }
            // Your eyes are still on the window, not where the words come.
            if from == .card, token.tag != .card { rampStart = due }
            show(at: due)
            if waiting { break }
        }
        if changed { repeated = token.looksLike(before) }
        return changed
    }

    private func show(at time: Double) {
        shownAt = time
        deadline = time + duration(at: time)
    }

    /// Whether to leave the word out for now: it's about to look the same as the last one.
    public func blank(at now: Double) -> Bool {
        playing && repeated && now - shownAt < min(Self.blinkSeconds, (deadline - shownAt) / 3)
    }

    private func restart(at now: Double) {
        hold = nil
        repeated = false
        rampStart = now
        show(at: now)
    }

    /// False when reading can't go on: the end of the book, a chapter that can't be read, or a `stop`.
    private func advance(at time: Double) -> Bool {
        wordsSinceJump += 1
        if wordsSinceJump > Self.settleWords { settled = true }
        if index + 1 < chapter.tokens.count {
            index += 1
            return true
        }
        guard open(chapterIndex + 1, at: { _ in 0 }) else { return false }
        if let idleSeconds, time - touch.at > idleSeconds {
            stop = .idle
            back = touch.place
        } else if stopsAtChapterEnd {
            stop = .chapterEnd
        }
        return stop == nil
    }

    /// Someone's there: a key or a click.
    public func touched(_ now: Double) { touch = (now, Place(chapter: chapterIndex, index: index)) }

    /// Runs something that moves the place, and remembers where reading was. A row of jumps keeps the first one's start.
    private func jumping(_ move: () -> Void) {
        let from = Place(chapter: chapterIndex, index: index)
        move()
        let to = Place(chapter: chapterIndex, index: index)
        guard from != to else { return }
        // Whoever jumped is here now.
        touch.place = to
        stop = nil
        stoppedAt = nil
        if settled { back = from }
        settled = false
        wordsSinceJump = 0
    }

    public var canGoBack: Bool { back.map { $0 != Place(chapter: chapterIndex, index: index) } ?? false }

    /// To the word you were reading before the last jump, paused. Again, and you're where you jumped to.
    public func goBack() {
        guard canGoBack, let target = back else { return }
        let from = Place(chapter: chapterIndex, index: index)
        guard target.chapter == chapterIndex || open(target.chapter, at: { _ in 0 }) else { return }
        pause()
        index = min(max(target.index, 0), chapter.tokens.count - 1)
        back = from
        settled = true
        stop = nil
        // You've been away from it, so it starts the sentence again.
        stoppedAt = -.infinity
    }

    private func open(_ target: Int, at token: (Chapter) -> Int) -> Bool {
        guard book.chapters.indices.contains(target), let next = load(target) else { return false }
        written = next
        chapter = next.paced(pacing)
        chapterIndex = target
        index = token(next)
        return true
    }

    public func play(_ now: Double) {
        guard !playing, !atEnd else { return }
        if let stoppedAt, now - stoppedAt > Self.breakSeconds, let start = start(ofSentence: token.sentence, in: chapter), start < index {
            index = start
        }
        stoppedAt = nil
        stop = nil
        settled = true
        touched(now)
        seenAt = now
        playing = true
        restart(at: now)
    }

    public func pause() {
        if playing { stoppedAt = seenAt }
        playing = false
        hold = nil
        slowSince = nil
    }

    /// Space went down. Paused, it plays at once. On a running card it starts a
    /// hold. On words it halves the speed at once; if it turns out to be a tap,
    /// `spaceUp` pauses.
    public func spaceDown(_ now: Double) {
        guard playing else { return play(now) }
        guard hold == nil, slowSince == nil else { return }
        if token.tag == .card {
            hold = (now, max(deadline - now, 0))
        } else {
            slowSince = now
            rescale(by: 2, now)
        }
    }

    /// Space came up. A tap pauses, or skips the card; a hold lets the words
    /// go back to full speed, or the card's countdown go on.
    public func spaceUp(_ now: Double) {
        if let since = slowSince {
            if now - since < Self.holdSeconds { return pause() }
            slowSince = nil
            rescale(by: 0.5, now)
            return
        }
        guard let held = hold else { return }
        hold = nil
        if now - held.since < Self.holdSeconds {
            deadline = now
            _ = turn(now)
        } else {
            // Never snatch the card away the moment the key is released.
            deadline = now + max(held.remaining, 0.5)
        }
    }

    public func changeSpeed(by delta: Int, _ now: Double) {
        let old = wpm
        wpm = min(max(wpm + delta, Self.speeds.lowerBound), Self.speeds.upperBound)
        let ratio = Double(old) / Double(wpm)
        rescale(by: ratio, now)
    }

    /// The word on screen keeps its share of time at the new speed.
    private func rescale(by ratio: Double, _ now: Double) {
        hold?.remaining *= ratio
        if playing {
            deadline = now + max(deadline - now, 0) * ratio
            shownAt = now - (now - shownAt) * ratio
        }
    }

    /// Back to the start of this sentence, or of the one before when already
    /// within its first few words.
    public func rewind(_ now: Double) {
        stoppedAt = nil
        stop = nil
        let sentence = token.sentence
        if let start = start(ofSentence: sentence, in: chapter), index > start + 2 {
            index = start
        } else if let start = stride(from: sentence - 1, through: 0, by: -1).lazy
            .compactMap({ self.start(ofSentence: $0, in: self.chapter) }).first
        {
            index = start
        } else if chapterIndex == 0 || !open(chapterIndex - 1, at: { lastSentence(of: $0) }) {
            index = 0
        }
        if playing { restart(at: now) }
    }

    /// On to the start of the next sentence, into the next chapter if need be.
    public func skip(_ now: Double) {
        stoppedAt = nil
        stop = nil
        let here = token.sentence
        if let next = chapter.tokens[index...].firstIndex(where: { $0.sentence > here && $0.tag != .pause }) {
            index = next
        } else if !open(chapterIndex + 1, at: { _ in 0 }) {
            return
        }
        if playing { restart(at: now) }
    }

    /// Step one token without any timing, for self-tests.
    public func skipForTest() {
        _ = advance(at: touch.at)
    }

    private func start(ofSentence id: Int, in chapter: Chapter) -> Int? {
        chapter.tokens.firstIndex { $0.sentence == id && $0.tag != .pause }
    }

    private func lastSentence(of chapter: Chapter) -> Int {
        guard let last = chapter.tokens.last(where: { $0.tag != .pause }) else { return 0 }
        return start(ofSentence: last.sentence, in: chapter) ?? 0
    }

    /// One visible step in this chapter, never into another. Blank pauses are
    /// skipped so one press is always one change on screen.
    public func step(by delta: Int) {
        pause()
        stoppedAt = nil
        stop = nil
        var at = index + delta
        while chapter.tokens.indices.contains(at) {
            if chapter.tokens[at].tag != .pause {
                index = at
                return
            }
            at += delta
        }
    }

    /// Land on `target` in this chapter, clamped and off any blank pause.
    public func jump(to target: Int) {
        pause()
        stoppedAt = nil
        var at = min(max(target, 0), chapter.tokens.count - 1)
        while at > 0, chapter.tokens[at].tag == .pause { at -= 1 }
        if chapter.tokens[at].tag == .pause { at = chapter.tokens.firstIndex { $0.tag != .pause } ?? 0 }
        jumping { index = at }
    }

    /// The first word of any chapter, paused. Does nothing if it can't be read.
    public func go(toChapter target: Int) {
        pause()
        stoppedAt = nil
        jumping { _ = open(target, at: { _ in 0 }) }
    }

    public func jumpChapter(by delta: Int, _ now: Double) {
        stoppedAt = nil
        jumping { if !open(chapterIndex + delta, at: { _ in 0 }), delta < 0 { index = 0 } }
        if playing { restart(at: now) }
    }
}
