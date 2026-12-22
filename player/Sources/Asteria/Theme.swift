import AppKit
import PlayerCore
import SwiftUI

/// The colours and the typeface in use. `AppModel.dress` changes them and has everything drawn again.
enum Theme {
    static var palette = Palette.named(.mocha)
    static var face = PlayerCore.Settings.ReadingFont.serif

    static var base: NSColor { NSColor(hex: palette.page) }
    static var mantle: NSColor { NSColor(hex: palette.panel) }
    static var surface: NSColor { NSColor(hex: palette.raised) }
    /// Lines and tracks. For text use `faint`.
    static var overlay: NSColor { NSColor(hex: palette.line) }
    static var faint: NSColor { NSColor(hex: palette.faint) }
    static var subtext: NSColor { NSColor(hex: palette.secondary) }
    static var text: NSColor { NSColor(hex: palette.text) }
    /// Your place, and nothing else.
    static var red: NSColor { NSColor(hex: palette.place) }
    static var teal: NSColor { NSColor(hex: palette.system) }
    static var lavender: NSColor { NSColor(hex: palette.message) }
    static var title: NSColor { NSColor(hex: palette.title) }
    static var error: NSColor { NSColor(hex: palette.error) }

    static var appearance: NSAppearance? { NSAppearance(named: palette.isDark ? .darkAqua : .aqua) }
    static var scheme: ColorScheme { palette.isDark ? .dark : .light }

    static func color(for tag: Tag) -> NSColor {
        switch tag {
        case .system: teal
        case .message: lavender
        case .title: title
        default: text
        }
    }

    /// The book's own voice: New York, San Francisco or its rounded cut, all part of macOS.
    /// Literata stands in for New York when it's bundled with the app.
    static func reading(_ size: CGFloat) -> NSFont { reading(size, face) }

    static func reading(_ size: CGFloat, _ face: PlayerCore.Settings.ReadingFont) -> NSFont {
        if face == .serif, let literata = NSFont(name: "Literata-Medium", size: size) { return literata }
        let system = NSFont.systemFont(ofSize: size, weight: .medium)
        let design: NSFontDescriptor.SystemDesign =
            switch face {
            case .serif: .serif
            case .sans: .default
            case .rounded: .rounded
            }
        return system.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? system
    }

    static func design(_ face: PlayerCore.Settings.ReadingFont) -> Font.Design {
        switch face {
        case .serif: .serif
        case .sans: .default
        case .rounded: .rounded
        }
    }

    static func registerBundledFonts() {
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

extension NSColor {
    convenience init(hex: Int) {
        self.init(
            srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(_ themed: KeyPath<Theme.Type, NSColor>) { self.init(nsColor: Theme.self[keyPath: themed]) }
}
