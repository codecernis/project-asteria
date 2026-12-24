import CGtk
import Foundation
import PlayerCore

/// A colour from the theme, thinned or not.
nonisolated struct Ink: Hashable, Sendable {
    var hex: Int
    var alpha = 1.0

    init(_ hex: Int, _ alpha: Double = 1) { (self.hex, self.alpha) = (hex, alpha) }
    @MainActor init(_ themed: KeyPath<Theme.Type, Int>) { self.init(Theme.self[keyPath: themed]) }
    func opacity(_ a: Double) -> Ink { Ink(hex, alpha * a) }

    func set(_ cr: OpaquePointer) {
        cairo_set_source_rgba(cr, Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255, alpha)
    }

    var css: String { "rgba(\(hex >> 16 & 0xFF),\(hex >> 8 & 0xFF),\(hex & 0xFF),\(alpha))" }
}

/// The colours and the typeface in use. `AppModel.dress` changes them and has everything drawn again.
enum Theme {
    static var palette = Palette.named(.mocha)
    static var face = PlayerCore.Settings.ReadingFont.serif

    static var base: Int { palette.page }
    static var mantle: Int { palette.panel }
    static var surface: Int { palette.raised }
    /// Lines and tracks. For text use `faint`.
    static var overlay: Int { palette.line }
    static var faint: Int { palette.faint }
    static var subtext: Int { palette.secondary }
    static var text: Int { palette.text }
    /// Your place, and nothing else.
    static var red: Int { palette.place }
    static var teal: Int { palette.system }
    static var lavender: Int { palette.message }
    static var title: Int { palette.title }
    static var error: Int { palette.error }

    static func color(for tag: Tag) -> Int {
        switch tag {
        case .system: teal
        case .message: lavender
        case .title: title
        default: text
        }
    }

    /// Literata and Nunito come with the app; sans is the desktop's own. Then whatever has the letters.
    static func family(_ face: PlayerCore.Settings.ReadingFont) -> String {
        switch face {
        case .serif: serif
        case .sans: sans
        case .rounded: "Nunito, \(sans)"
        }
    }
    static let serif = "Literata, Noto Serif, DejaVu Serif, serif"
    static var sans = "sans-serif"
    static func reading(_ size: Double) -> Typeface { reading(size, face) }
    static func reading(_ size: Double, _ face: PlayerCore.Settings.ReadingFont) -> Typeface { Typeface(family: family(face), size: size, weight: 500) }

    /// Beside the program, in `fonts`.
    static func registerBundledFonts() {
        guard let folder = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().appending(path: "fonts") else { return }
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "ttf" {
            _ = FcConfigAppFontAddFile(FcConfigGetCurrent(), file.path)
        }
    }

    /// What the desktop's own text is set in.
    static func learnSystemFont() {
        guard let name = asteria_system_font() else { return }
        defer { g_free(name) }
        let font = pango_font_description_from_string(name)
        defer { pango_font_description_free(font) }
        if let family = pango_font_description_get_family(font) { sans = "\(String(cString: family)), sans-serif" }
    }
}

// The paused text says its colours the way SwiftUI does, so `Peek` is one file for both systems.
nonisolated enum InkKey: AttributedStringKey {
    typealias Value = Ink
    static let name = "asteria.ink"
}
nonisolated enum BehindKey: AttributedStringKey {
    typealias Value = Ink
    static let name = "asteria.behind"
}
extension AttributedString {
    var foregroundColor: Ink? { get { self[InkKey.self] } set { self[InkKey.self] = newValue } }
    var backgroundColor: Ink? { get { self[BehindKey.self] } set { self[BehindKey.self] = newValue } }
}
