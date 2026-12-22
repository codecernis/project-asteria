import Foundation

/// A theme's colours, by what they're for, as 0xRRGGBB.
public struct Palette: Equatable, Sendable {
    public let isDark: Bool
    /// The page, a panel on it, and what's raised on either: buttons and picked rows.
    public let page, panel, raised: Int
    /// Lines and tracks, never text.
    public let line: Int
    public let text, secondary, faint: Int
    /// Your place: the anchor letter, the map's mark, progress. Nothing else.
    public let place: Int
    /// Status windows, messages, scene titles, as in the text.
    public let system, message, title: Int
    public let error: Int

    public static func named(_ name: Settings.ThemeName) -> Palette {
        switch name {
        // Catppuccin Mocha.
        case .mocha:
            Palette(
                isDark: true, page: 0x1E1E2E, panel: 0x181825, raised: 0x313244, line: 0x6C7086, text: 0xCDD6F4,
                secondary: 0xA6ADC8, faint: 0x9399B2, place: 0xF38BA8, system: 0x94E2D5, message: 0xB4BEFE,
                title: 0xF9E2AF, error: 0xFAB387)
        // Black, with the text softened so it doesn't glare in the dark.
        case .night:
            Palette(
                isDark: true, page: 0x000000, panel: 0x0E0E12, raised: 0x1E1E26, line: 0x5A5D6E, text: 0xC4C7D4,
                secondary: 0x9599AD, faint: 0x868A9E, place: 0xF0718F, system: 0x7CC7BB, message: 0xA3AEEB,
                title: 0xE6CF9C, error: 0xE8A27C)
        // Everforest, dark and hard.
        case .everforest:
            Palette(
                isDark: true, page: 0x272E33, panel: 0x1E2326, raised: 0x374145, line: 0x7A8478, text: 0xD3C6AA,
                secondary: 0xA9B4AB, faint: 0x9DA9A0, place: 0xE67E80, system: 0x83C092, message: 0x7FBBB3,
                title: 0xDBBC7F, error: 0xE69875)
        case .paper:
            Palette(
                isDark: false, page: 0xF7F3EA, panel: 0xFFFDF7, raised: 0xE9E2D3, line: 0xA79F90, text: 0x2B2823,
                secondary: 0x5C554B, faint: 0x6A6358, place: 0xBE2F4C, system: 0x0F6E64, message: 0x4A55B0,
                title: 0x7A4E00, error: 0xA3410B)
        }
    }

    /// How far apart two colours are in lightness, from 1 to 21, as web accessibility counts it.
    public static func contrast(_ a: Int, _ b: Int) -> Double {
        func light(_ hex: Int) -> Double {
            func part(_ shift: Int) -> Double {
                let c = Double(hex >> shift & 0xFF) / 255
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * part(16) + 0.7152 * part(8) + 0.0722 * part(0)
        }
        let (x, y) = (light(a), light(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}
