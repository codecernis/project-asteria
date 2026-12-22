import AppKit

/// The cover that opens into its book, and closes back into the library. The new screen is live underneath from
/// the first frame; this only sits on top, takes no clicks, and goes the moment a key is pressed.
/// Core Animation moves one picture, so it costs the word clock nothing.
final class CoverFlight {
    private final class Sheet: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var isFlipped: Bool { true }
    }

    private var sheet: Sheet?
    var flying: Bool { sheet != nil }
    /// Every movement shows its start until it begins. Without that, the first frame can show where it ends.
    var holdsItsStart: Bool {
        let moves = (sheet?.layer?.sublayers ?? []).flatMap { layer in (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) } }
        return !moves.isEmpty && moves.allSatisfy { [.both, .backwards].contains($0.fillMode) }
    }
    /// The library's own copy is covered while the flying one lands on it.
    var hidesLanding: Bool { sheet?.layer?.sublayers?.contains { $0.name == "landing" } == true }

    func cancel() {
        sheet?.removeFromSuperview()
        sheet = nil
    }

    /// From the grid to the middle of the window, where it gives way to the page. `rect` is in the view's coordinates;
    /// without one, or with Reduce Motion, the page just fades in.
    func open(_ image: NSImage?, from rect: CGRect?, in view: NSView) {
        fly(image, in: view, from: rect, to: middle(of: view), leaving: true)
    }

    /// Covers the page now; `land` says where the cover goes once the library has been laid out.
    func close(_ image: NSImage?, in view: NSView, land: @escaping () -> CGRect?) {
        let sheet = cover(view)
        let start = middle(of: view)
        let layer = image.map { picture($0, at: start) }
        if let layer, !Motion.reduced {
            layer.opacity = 0
            sheet.layer?.addSublayer(layer)
        }
        // SwiftUI puts the library up at the end of this turn of the run loop.
        DispatchQueue.main.async { [weak self, weak sheet] in
            guard let self, let sheet, sheet === self.sheet else { return }
            view.layoutSubtreeIfNeeded()
            fly(image, in: view, from: land() == nil ? nil : start, to: land() ?? start, leaving: false)
        }
    }

    private func middle(of view: NSView) -> CGRect {
        let size = CGSize(width: 285, height: 427.5)
        return CGRect(x: view.bounds.midX - size.width / 2, y: view.bounds.midY - size.height / 2, width: size.width, height: size.height)
    }

    private func cover(_ view: NSView) -> Sheet {
        cancel()
        let sheet = Sheet(frame: view.bounds)
        sheet.wantsLayer = true
        sheet.autoresizingMask = [.width, .height]
        view.addSubview(sheet)
        let page = CALayer()
        page.name = "page"
        page.frame = sheet.bounds
        page.backgroundColor = Theme.base.cgColor
        sheet.layer?.addSublayer(page)
        self.sheet = sheet
        return sheet
    }

    private func picture(_ image: NSImage, at rect: CGRect) -> CALayer {
        let layer = CALayer()
        layer.frame = rect
        layer.contents = image
        layer.contentsGravity = .resizeAspectFill
        layer.masksToBounds = true
        layer.cornerRadius = 6 * rect.width / CoverGrid.cell
        return layer
    }

    private func fly(_ image: NSImage?, in view: NSView, from: CGRect?, to: CGRect, leaving: Bool) {
        let sheet = cover(view)
        guard let page = sheet.layer?.sublayers?.first else { return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak sheet] in
            MainActor.assumeIsolated {
                if let sheet, sheet === self?.sheet { self?.cancel() }
            }
        }
        let now = CACurrentMediaTime()
        func fade(_ layer: CALayer, from: Float, to: Float, after: Double, for length: Double) {
            let fade = CABasicAnimation(keyPath: "opacity")
            (fade.fromValue, fade.toValue) = (from, to)
            fade.beginTime = now + after
            fade.duration = length
            fade.fillMode = .both
            fade.isRemovedOnCompletion = false
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: "fade")
        }
        if let image, let from, !Motion.reduced {
            if !leaving {
                let landing = CALayer()
                landing.name = "landing"
                landing.frame = to
                landing.cornerRadius = 6
                landing.backgroundColor = Theme.base.cgColor
                sheet.layer?.addSublayer(landing)
            }
            let layer = picture(image, at: to)
            sheet.layer?.addSublayer(layer)
            func spring(_ path: String, _ start: Any, _ end: Any) {
                let spring = CASpringAnimation(perceptualDuration: 0.38, bounce: 0)
                spring.keyPath = path
                (spring.fromValue, spring.toValue) = (start, end)
                spring.duration = 0.45
                spring.fillMode = .both
                layer.add(spring, forKey: path)
            }
            spring("position", CGPoint(x: from.midX, y: from.midY), CGPoint(x: to.midX, y: to.midY))
            spring("bounds.size", from.size, to.size)
            spring("cornerRadius", 6 * from.width / CoverGrid.cell, 6 * to.width / CoverGrid.cell)
            if leaving {
                fade(layer, from: 1, to: 0, after: 0.12, for: 0.2)
                fade(page, from: 1, to: 0, after: 0.12, for: 0.2)
            } else {
                fade(layer, from: 0.4, to: 1, after: 0, for: 0.1)
                fade(page, from: 1, to: 0, after: 0.05, for: 0.25)
            }
        } else {
            fade(page, from: 1, to: 0, after: 0, for: 0.15)
        }
        CATransaction.commit()
    }
}
