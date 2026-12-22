import AppKit
import PlayerCore
import SwiftUI

/// The word at the top of Settings: a real reader over a few made-up lines, so a choice can be seen and not guessed at.
struct SamplePlayer: NSViewRepresentable {
    let settings: PlayerCore.Settings
    let wpm: Int
    /// Runs, or shows one still word.
    let plays: Bool

    func makeNSView(context: Context) -> Player { Player() }
    func updateNSView(_ view: Player, context: Context) { view.show(settings, wpm: wpm, plays: plays) }
    static func dismantleNSView(_ view: Player, coordinator: ()) { view.stop() }

    final class Player: NSView {
        private let word = WordView()
        private var reader: Reader?
        private var choice: (Pacing, Int, Bool)?
        private var plays = false

        init() {
            super.init(frame: .zero)
            word.fixedSize = 30
            word.autoresizingMask = [.width, .height]
            addSubview(word)
            word.onFrame = { [unowned self] at, length in frame(at, length) }
            setAccessibilityElement(false)
        }

        required init?(coder: NSCoder) { fatalError() }

        func show(_ settings: PlayerCore.Settings, wpm: Int, plays: Bool) {
            word.textScale = settings.textScale
            word.guides = settings.guides
            word.needsDisplay = true  // the colours or the typeface may be new
            self.plays = plays && !Motion.reduced
            let pacing = Pacing(pauses: settings.pauses)
            if choice == nil || choice! != (pacing, wpm, settings.rampUp) {
                choice = (pacing, wpm, settings.rampUp)
                begin()
            }
            run()
        }

        func stop() { word.running = false }

        private func begin() {
            guard let choice else { return }
            reader = Sample.reader(wpm: choice.1, pacing: choice.0, ramp: choice.2)
            if !plays { reader?.jump(to: 1) }
            word.token = reader?.token
        }

        /// Only while this window is the one in use: the book must never have to share.
        private func run() {
            let on = plays && window?.isKeyWindow == true
            if on, reader?.playing == false { reader?.play(CACurrentMediaTime()) }
            if !on { reader?.pause() }
            word.running = on
        }

        private func frame(_ at: Double, _ length: Double) {
            guard let reader else { return }
            if reader.tick(at, frame: length) {
                if reader.atEnd, !reader.playing {
                    begin()
                    self.reader?.play(at)
                }
                word.token = self.reader?.token
            }
            word.blank = self.reader?.blank(at: at) ?? false
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return stop() }
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(keyChanged), name: name, object: window)
            }
            run()
        }

        @objc private func keyChanged(_: Notification) { run() }
    }
}
