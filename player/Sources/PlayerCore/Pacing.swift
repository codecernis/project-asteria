import Foundation

/// The reader's own taste in timing, laid over the times the importer wrote.
public struct Pacing: Equatable, Sendable {
    public enum Pauses: String, Codable, CaseIterable, Sendable { case short, normal, long }
    public enum Cards: String, Codable, CaseIterable, Sendable { case shorter, normal, longer, wait }

    public var pauses: Pauses
    public var cards: Cards

    public init(pauses: Pauses = .normal, cards: Cards = .normal) {
        self.pauses = pauses
        self.cards = cards
    }
}

extension Pacing.Pauses {
    /// How much of the importer's rest to keep: a full stop is 2.2 plain words as written, so 1.6, 2.2 or 2.8.
    var share: Double {
        switch self {
        case .short: 0.5
        case .normal: 1
        case .long: 1.5
        }
    }
}

extension Pacing.Cards {
    var share: Double {
        switch self {
        case .shorter: 0.7
        case .longer: 1.5
        case .normal, .wait: 1
        }
    }
}

extension Pacing {
    /// The importer gives a scene break 2 words: 0.3 s at 400 wpm, over before you see it.
    static let sceneBreak = (written: 2.0, shown: 5.0)

    /// The weight a token should have. The importer multiplies a word's length by its rest, so the rest comes
    /// back out by dividing. That holds for 8.3 million words of real books; the few it doesn't are left alone.
    func weight(of token: Token) -> Double {
        switch token.tag {
        case .card: return token.weight * cards.share
        case .pause: return token.weight == Self.sceneBreak.written ? Self.sceneBreak.shown : token.weight
        case .title: return token.weight
        case .normal, .system, .message:
            guard pauses != .normal, token.weight > 1 else { return token.weight }
            let length = Self.lengthFactor(token.text)
            let rest = token.weight / length
            return rest > 1.001 ? length * (1 + (rest - 1) * pauses.share) : token.weight
        }
    }

    /// `length_factor` and `letters` in src/token.rs.
    static func lengthFactor(_ text: String) -> Double {
        var letters = 0
        for scalar in text.unicodeScalars {
            let known = scalar.properties
            switch known.generalCategory {
            case .decimalNumber, .letterNumber, .otherNumber: letters += 1
            default: if known.isAlphabetic { letters += 1 }
            }
        }
        return min(1 + 0.1 * Double(max(letters - 5, 0)), 1.8)
    }
}

extension Chapter {
    /// The same words in the same places, with the reader's timing.
    public func paced(_ pacing: Pacing) -> Chapter {
        Chapter(title: title, paragraphs: paragraphs, tokens: tokens.map { token in
            let weight = pacing.weight(of: token)
            return weight == token.weight ? token : token.weighing(weight)
        })
    }
}

extension Token {
    func weighing(_ weight: Double) -> Token {
        Token(text: text, tag: tag, anchor: anchor, weight: weight, sentence: sentence, paragraph: paragraph, glue: glue)
    }
}
