import AppKit
import PlayerCore

/// Reader keys, and the two things that open over the reader: the zoom and the chapter list.
extension AppModel {
    func readerKeyDown(_ key: Key, isRepeat: Bool, _ reader: Reader, _ now: Double) -> Bool {
        if chapterListVisible { return chapterListKey(key, isRepeat: isRepeat) }
        if zoomVisible {
            // Only `m` (held) and Esc mean anything with the zoom open.
            if key == .escape, !isRepeat { closeZoom(resume: false) }
            return true
        }
        switch key {
        case .space: if !isRepeat { reader.spaceDown(now) }
        case .left, .right:
            reader.changeSpeed(by: key == .right ? Reader.step : -Reader.step, now)
            flashSpeed()
        case .up: changeText(by: Settings.textStep)
        case .down: changeText(by: -Settings.textStep)
        case .rewind: reader.rewind(now)
        case .skip: reader.skip(now)
        case .previousChapter, .nextChapter:
            let (from, by) = (reader.chapterIndex, key == .nextChapter ? 1 : -1)
            reader.jumpChapter(by: by, now)
            // A chapter that exists but didn't open can't be read.
            if reader.chapterIndex == from, reader.book.chapters.indices.contains(from + by) { chapterLost() }
        case .wordBack: reader.step(by: -1)
        case .wordForward: reader.step(by: 1)
        case .chapters:
            if !isRepeat { openChapterList() }
            return true
        case .minimap:
            if !isRepeat { mapDown() }
            return true
        case .escape:
            // A held Esc must not go on to close the book after closing an overlay.
            if !isRepeat { closeToGrid() }
            return true
        case .back:
            if !isRepeat { reader.goBack() }
        // Space skips a status window; this pauses on one.
        case .enter:
            guard !isRepeat else { return true }
            if reader.playing { reader.pause() } else { reader.play(now) }
        }
        refresh(at: now)
        // A held j or k would write the file on every repeat; keyUp saves instead.
        if !reader.playing, !isRepeat { save() }
        return true
    }

    /// Rounded, so ten steps up from 0.6 land on 1.6 and not 1.5999999.
    func changeText(by step: Double) {
        change { $0.textScale = (($0.textScale + step) * 10).rounded() / 10 }
    }

    /// For laying out what's under the word. From the space there is, not the word view's own size:
    /// that isn't set yet when the first book opens, and nothing would say when it is.
    func wordSize(in size: CGSize) -> CGFloat { WordView.fontSize(in: size, scale: settings.textScale) }

    // MARK: m: tap or hold

    func mapDown() {
        guard mapTimer == nil else { return }
        mapTimer = Timer(timeInterval: Reader.holdSeconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.openZoom() }
        }
        RunLoop.main.add(mapTimer!, forMode: .common)
    }

    /// Up before the timer fired is a tap; after it, the end of a hold.
    func mapUp() {
        if let timer = mapTimer {
            timer.invalidate()
            mapTimer = nil
            toggleMinimap()
        } else {
            closeZoom(resume: true)
        }
    }

    func openZoom() {
        mapTimer = nil
        guard let reader, !zoomVisible, !chapterListVisible else { return }
        zoomResumes = reader.playing
        zoomClicked = false
        reader.pause()
        // Sized before it's shown, so the chapter is laid out and centred on the word at once.
        let window = wordView.window?.contentView?.bounds.size ?? CGSize(width: 960, height: 600)
        zoomSize = CGSize(width: (window.width * 0.64).rounded(), height: (window.height * 0.76).rounded())
        zoomView.frame.size = zoomSize
        zoomView.show(reader.chapter, current: reader.index)
        zoomVisible = true
        refresh()
    }

    /// Resuming is for a released key; Esc and lost focus leave it paused. A click in the zoom has moved the place, so that stays paused too.
    func closeZoom(resume: Bool) {
        guard zoomVisible else { return }
        zoomVisible = false
        let now = CACurrentMediaTime()
        if resume, zoomResumes, !zoomClicked { reader?.play(now) }
        zoomResumes = false
        refresh(at: now)
        save()
    }

    /// A click on a word: go there and stay paused.
    func zoomPick(_ token: Int) {
        guard let reader, zoomVisible else { return }
        reader.jump(to: token)
        zoomClicked = true
        zoomView.current = reader.index
        refresh()
        save()
    }

    // MARK: Chapter list

    func openChapterList() {
        guard let reader else { return }
        reader.pause()
        chapterQuery = ""
        chapterMatches = Array(reader.book.chapters.indices)
        chapterSelected = reader.chapterIndex
        chapterListVisible = true
        refresh()
    }

    func closeChapterList() {
        guard chapterListVisible else { return }
        chapterListVisible = false
        // Now, not when SwiftUI takes the search box down: a key pressed before that would go into it.
        mainWindow?.makeFirstResponder(nil)
    }

    func searchChapters(_ query: String) {
        // The field reports its own opening; that must not undo the picked row.
        guard let reader, query != chapterQuery else { return }
        chapterQuery = query
        chapterMatches = ChapterFilter.matches(query, in: reader.book.chapters.map(\.title))
        chapterSelected = 0
    }

    /// Goes to the chapter's first word and stays paused.
    func chooseChapter(at row: Int) {
        guard let reader, chapterMatches.indices.contains(row) else { return }
        let chapter = chapterMatches[row]
        closeChapterList()
        // Already in it: that's no reason to lose the word.
        guard chapter != reader.chapterIndex else { return }
        reader.go(toChapter: chapter)
        refresh()
        save()
    }

    /// Letters and the cursor keys belong to the search field; only these are the list's.
    private func chapterListKey(_ key: Key, isRepeat: Bool) -> Bool {
        switch key {
        case .up: chapterSelected = max(chapterSelected - 1, 0)
        case .down: chapterSelected = max(min(chapterSelected + 1, chapterMatches.count - 1), 0)
        case .enter: chooseChapter(at: chapterSelected)
        case .escape: closeChapterList()
        // The t that opened the list, still held: not the start of a search.
        case .chapters where isRepeat && chapterQuery.isEmpty: break
        default: return false
        }
        return true
    }

    /// The book is going away, or another is opening.
    func endOverlays() {
        mapTimer?.invalidate()
        mapTimer = nil
        zoomVisible = false
        zoomResumes = false
        closeChapterList()
    }
}
