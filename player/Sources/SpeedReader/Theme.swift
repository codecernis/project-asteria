import AppKit
import PlayerCore
import SwiftUI

/// Catppuccin Mocha.
enum Theme {
    static let base = NSColor(hex: 0x1E1E2E)
    static let mantle = NSColor(hex: 0x181825)
    static let surface = NSColor(hex: 0x313244)
    static let overlay = NSColor(hex: 0x6C7086)
    static let subtext = NSColor(hex: 0xA6ADC8)
    static let text = NSColor(hex: 0xCDD6F4)
    static let red = NSColor(hex: 0xF38BA8)
    static let teal = NSColor(hex: 0x94E2D5)
    static let lavender = NSColor(hex: 0xB4BEFE)
    static let mauve = NSColor(hex: 0xCBA6F7)

    static func color(for tag: Tag) -> NSColor {
        switch tag {
        case .system: teal
        case .message: lavender
        case .title: mauve
        default: text
        }
    }

    /// Literata when it's bundled with the app, otherwise Apple's New York.
    static func reading(_ size: CGFloat) -> NSFont {
        if let literata = NSFont(name: "Literata-Medium", size: size) { return literata }
        let system = NSFont.systemFont(ofSize: size, weight: .medium)
        return system.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? system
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
