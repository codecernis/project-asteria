import Foundation

/// `settings.json` in the home folder. A missing key takes its default, an
/// unknown one is ignored, so a file from an older or newer version still loads.
public struct Settings: Codable, Equatable, Sendable {
    /// nil until the reader sets one.
    public var defaultWpm: Int?
    public var rampUp = true
    public var textScale = 1.0 {
        didSet { textScale = Self.clamp(textScale) }
    }
    public var watchFolder: String?
    public var watching = false
    /// File name to "size-mtime", for files already handled in the watched folder.
    public var seen: [String: String] = [:]

    /// How long to rest at commas and full stops, and how long status windows stay up.
    public var pauses = Pacing.Pauses.normal
    public var cards = Pacing.Cards.normal
    /// Stop before the next chapter instead of reading on.
    public var stopsAtChapterEnd = false
    /// Stop at a chapter's end after this long with no key or click. 0 is never.
    public var idleMinutes = 20
    public var theme = ThemeName.mocha
    public var font = ReadingFont.serif
    /// The lines and ticks around the word.
    public var guides = true
    /// The list of keys, while paused.
    public var keyHints = true
    /// Hide everything but the word while reading, not just dim it.
    public var wordOnly = false
    public var minimapLeft = false

    public enum ThemeName: String, Codable, CaseIterable, Sendable { case mocha, night, everforest, paper }
    public enum ReadingFont: String, Codable, CaseIterable, Sendable { case serif, sans, rounded }

    public static let textScales = 0.6...1.6
    public static let textStep = 0.1

    public init() {}

    static func clamp(_ scale: Double) -> Double {
        min(max(scale, textScales.lowerBound), textScales.upperBound)
    }

    enum Keys: String, CodingKey {
        case defaultWpm, rampUp, textScale, watchFolder, watching, seen
        case pauses, cards, stopsAtChapterEnd, idleMinutes, theme, font, guides, keyHints, wordOnly, minimapLeft
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        defaultWpm = try c.decodeIfPresent(Int.self, forKey: .defaultWpm)
        rampUp = try c.decodeIfPresent(Bool.self, forKey: .rampUp) ?? true
        textScale = Self.clamp(try c.decodeIfPresent(Double.self, forKey: .textScale) ?? 1)
        watchFolder = try c.decodeIfPresent(String.self, forKey: .watchFolder)
        watching = try c.decodeIfPresent(Bool.self, forKey: .watching) ?? false
        seen = try c.decodeIfPresent([String: String].self, forKey: .seen) ?? [:]
        // A choice this version doesn't know, from a newer one or a slip by hand, takes its default. Failing here
        // would call the whole file damaged and forget the watched folder with it.
        func choice<T: Decodable>(_ key: Keys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        pauses = choice(.pauses, pauses)
        cards = choice(.cards, cards)
        stopsAtChapterEnd = choice(.stopsAtChapterEnd, stopsAtChapterEnd)
        idleMinutes = min(max(choice(.idleMinutes, idleMinutes), 0), 24 * 60)
        theme = choice(.theme, theme)
        font = choice(.font, font)
        guides = choice(.guides, guides)
        keyHints = choice(.keyHints, keyHints)
        wordOnly = choice(.wordOnly, wordOnly)
        minimapLeft = choice(.minimapLeft, minimapLeft)
    }
}
