import AppKit
import SwiftUI

/// Every movement in the app is one of these four. Things may arrive softly, but leave at once if they cover the
/// word or hold the keyboard, and no key ever waits for one. With Reduce Motion on, they're all a short fade.
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// A cover opening into its book.
    static var glide: Animation { reduced ? fade : .spring(duration: 0.38, bounce: 0) }
    /// Things arriving.
    static var settle: Animation { reduced ? fade : .spring(duration: 0.3, bounce: 0.15) }
    /// Things following your hand.
    static var snap: Animation { reduced ? fade : .spring(duration: 0.22, bounce: 0) }
    static let fade = Animation.easeOut(duration: 0.15)

    /// Fades in from a little way off; gone the moment it's not wanted.
    static func arrive(from edge: CGFloat = 0, scale: CGFloat = 1) -> AnyTransition {
        let move: AnyTransition = reduced ? .identity : .offset(y: edge).combined(with: .scale(scale: scale))
        return .asymmetric(insertion: .opacity.combined(with: move), removal: .identity)
    }

    /// Fades both ways.
    static func pass(from edge: CGFloat = 0) -> AnyTransition {
        reduced ? .opacity : .opacity.combined(with: .offset(y: edge))
    }
}

/// Gives a little under the finger.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.reduced ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(Motion.snap, value: configuration.isPressed)
    }
}
