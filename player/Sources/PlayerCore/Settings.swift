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

    public static let textScales = 0.6...1.6
    public static let textStep = 0.1

    public init() {}

    static func clamp(_ scale: Double) -> Double {
        min(max(scale, textScales.lowerBound), textScales.upperBound)
    }

    enum Keys: String, CodingKey {
        case defaultWpm, rampUp, textScale, watchFolder, watching, seen
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        defaultWpm = try c.decodeIfPresent(Int.self, forKey: .defaultWpm)
        rampUp = try c.decodeIfPresent(Bool.self, forKey: .rampUp) ?? true
        textScale = Self.clamp(try c.decodeIfPresent(Double.self, forKey: .textScale) ?? 1)
        watchFolder = try c.decodeIfPresent(String.self, forKey: .watchFolder)
        watching = try c.decodeIfPresent(Bool.self, forKey: .watching) ?? false
        seen = try c.decodeIfPresent([String: String].self, forKey: .seen) ?? [:]
    }
}
