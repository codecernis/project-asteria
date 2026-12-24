import Foundation
import PlayerCore

/// What the screens say and how the library is laid out, the same on every system.
enum Wording {
    /// In the order they're shown. The lowest `rank` stays longest.
    typealias Hint = (keys: String, does: String, rank: Int)
    static func hints(canGoBack: Bool) -> [Hint] {
        [
            ("space", "read", 0), ("return", "pause", 7), ("← →", "speed", 2), ("[ ]", "sentence", 6), ("j k", "word", 9), ("h l", "chapter", 5),
            ("↑ ↓", "size", 8), ("t", "chapters", 3), ("m", "map", 4),
        ] + (canGoBack ? [("b", "back", 1)] : []) + [("esc", "library", 1)]
    }

    /// Why it stopped by itself.
    static func notice(_ stop: Reader.Stop?) -> String? {
        switch stop {
        case .chapterEnd: "End of the chapter. Space reads on."
        case .idle: "No key for a while, so reading stopped here. b goes back to the last one."
        case nil: nil
        }
    }

    /// Half the speed while Space is held; 325 gives 162.5.
    static func speed(_ wpm: Int, slowed: Bool) -> String {
        slowed ? "\(String(format: "%g", Double(wpm) / 2)) wpm, half speed" : "\(wpm) wpm"
    }

    /// Beside a status window's countdown.
    static func countdown(_ model: AppModel) -> String {
        if !model.playing { return "paused" }
        if model.waiting { return "space to go on" }
        return model.holding ? "held" : "\(model.cardSeconds)s"
    }

    /// `Name: value`, when it's short enough to be a stat and not a sentence.
    static func stat(_ line: String) -> (name: String, value: String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let name = line[..<colon].trimmingCharacters(in: .whitespaces)
        let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return name.isEmpty || value.isEmpty || name.count > 24 ? nil : (name, value)
    }
}

/// "New", "Just started" or a percentage.
func progressLabel(_ fraction: Double) -> String {
    if fraction <= 0 { return "New" }
    if fraction < 0.001 { return "Just started" }
    return fraction.formatted(.percent.precision(.fractionLength(fraction < 0.1 ? 1 : 0)))
}

/// How the covers share a width: as many as fit 24 pt apart, then spread to both margins.
struct GridColumns: Equatable {
    static let cell: CGFloat = 150
    static let rowGap: CGFloat = 32
    /// Cover, title, progress. Fixed, so a click's cell is plain arithmetic.
    static let cellHeight: CGFloat = cell * 1.5 + 8 + 36 + 8 + 16

    let count: Int
    let gap: CGFloat

    init(width: CGFloat) {
        count = max(1, Int((width + 24) / (Self.cell + 24)))
        gap = count > 1 ? (width - CGFloat(count) * Self.cell) / CGFloat(count - 1) : 24
    }

    /// A cover, in the grid's own coordinates.
    func cover(_ i: Int) -> CGRect {
        CGRect(x: CGFloat(i % count) * (Self.cell + gap), y: CGFloat(i / count) * (Self.cellHeight + Self.rowGap), width: Self.cell, height: Self.cell * 1.5)
    }

    /// The cell under a point, or nil between cells.
    func index(at point: CGPoint, of total: Int) -> Int? {
        guard point.x >= 0, point.y >= 0 else { return nil }
        let (column, row) = (Int(point.x / (Self.cell + gap)), Int(point.y / (Self.cellHeight + Self.rowGap)))
        guard column < count, point.x - CGFloat(column) * (Self.cell + gap) < Self.cell, point.y - CGFloat(row) * (Self.cellHeight + Self.rowGap) < Self.cellHeight
        else { return nil }
        let i = row * count + column
        return i < total ? i : nil
    }
}
