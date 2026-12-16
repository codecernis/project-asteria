import Foundation

/// Book packs as written by the Rust compiler. The format is described in
/// docs/superpowers/plans/2026-12-16-speed-reader.md.
public let packFormatVersion = 1

public enum Tag: String, Decodable, Sendable {
    case normal, system, message, title, pause, card
}

public struct Token: Decodable, Equatable, Sendable {
    public let text: String
    public let tag: Tag
    /// Offset of the anchor letter, in Unicode scalars.
    public let anchor: Int
    /// Duration as a multiple of one plain word (60 / wpm seconds).
    public let weight: Double
    public let sentence: Int
    public let paragraph: Int
    /// No space before the next token (a split "word—word").
    public let glue: Bool

    public init(
        text: String, tag: Tag = .normal, anchor: Int = 0, weight: Double = 1, sentence: Int = 0,
        paragraph: Int = 0, glue: Bool = false
    ) {
        self.text = text
        self.tag = tag
        self.anchor = anchor
        self.weight = weight
        self.sentence = sentence
        self.paragraph = paragraph
        self.glue = glue
    }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        text = try c.decode(String.self)
        tag = try c.decode(Tag.self)
        anchor = try c.decode(Int.self)
        weight = try c.decode(Double.self)
        sentence = try c.decode(Int.self)
        paragraph = try c.decode(Int.self)
        glue = try c.decode(Int.self) != 0
    }

    /// The anchor letter's place in `text`, as UTF-16 for Core Text.
    public var anchorRange: NSRange {
        let scalars = text.unicodeScalars
        guard let start = scalars.index(scalars.startIndex, offsetBy: anchor, limitedBy: scalars.endIndex),
            start < scalars.endIndex
        else { return NSRange(location: 0, length: 0) }
        return NSRange(text.rangeOfComposedCharacterSequence(at: start), in: text)
    }
}

public struct Paragraph: Decodable, Equatable, Sendable {
    public let start: Int
    public let hash: String

    public init(start: Int, hash: String) {
        self.start = start
        self.hash = hash
    }
}

public struct Chapter: Decodable, Sendable {
    public let title: String
    public let paragraphs: [Paragraph]
    public let tokens: [Token]
    /// `weightAfter[i]` is the weight of every token after `i`.
    public let weightAfter: [Double]

    public init(title: String, paragraphs: [Paragraph], tokens: [Token]) {
        self.title = title
        self.paragraphs = paragraphs
        self.tokens = tokens
        var after = [Double](repeating: 0, count: tokens.count)
        for i in stride(from: tokens.count - 2, through: 0, by: -1) {
            after[i] = after[i + 1] + tokens[i + 1].weight
        }
        weightAfter = after
    }

    enum Keys: String, CodingKey {
        case format_version, title, paragraphs, tokens
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        try checkVersion(c.decode(Int.self, forKey: .format_version), decoder)
        let tokens = try c.decode([Token].self, forKey: .tokens)
        let paragraphs = try c.decode([Paragraph].self, forKey: .paragraphs)
        guard !tokens.isEmpty, !paragraphs.isEmpty, paragraphs.allSatisfy({ tokens.indices.contains($0.start) }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "empty chapter"))
        }
        self.init(title: try c.decode(String.self, forKey: .title), paragraphs: paragraphs, tokens: tokens)
    }

    /// Token indices of a paragraph, without its closing pause.
    public func range(ofParagraph p: Int) -> Range<Int> {
        let end = p + 1 < paragraphs.count ? paragraphs[p + 1].start : tokens.count
        let start = paragraphs[p].start
        return end - start > 1 && tokens[end - 1].tag == .pause ? start..<end - 1 : start..<end
    }
}

public struct BookInfo: Decodable, Identifiable, Sendable {
    public struct ChapterInfo: Decodable, Sendable {
        public let title: String
        public let words: Int
        public let weight: Double

        public init(title: String, words: Int, weight: Double) {
            self.title = title
            self.words = words
            self.weight = weight
        }
    }

    public let id: String
    public let title: String
    public let author: String
    public let chapters: [ChapterInfo]

    enum Keys: String, CodingKey {
        case format_version, id, title, author, chapters
    }

    public init(id: String, title: String, author: String, chapters: [ChapterInfo]) {
        self.id = id
        self.title = title
        self.author = author
        self.chapters = chapters
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        try checkVersion(c.decode(Int.self, forKey: .format_version), decoder)
        self.init(
            id: try c.decode(String.self, forKey: .id), title: try c.decode(String.self, forKey: .title),
            author: try c.decode(String.self, forKey: .author),
            chapters: try c.decode([ChapterInfo].self, forKey: .chapters))
    }

    /// How far through the book a chapter and a fraction of it is, from 0 to 1.
    public func fraction(chapter: Int, within: Double) -> Double {
        let total = chapters.reduce(0) { $0 + $1.weight }
        guard total > 0, chapters.indices.contains(chapter) else { return 0 }
        let before = chapters[..<chapter].reduce(0) { $0 + $1.weight }
        return min(1, (before + within * chapters[chapter].weight) / total)
    }
}

private func checkVersion(_ version: Int, _ decoder: Decoder) throws {
    guard version == packFormatVersion else {
        throw DecodingError.dataCorrupted(
            .init(codingPath: decoder.codingPath, debugDescription: "pack format \(version); import the book again"))
    }
}

/// Everything on disk: packs under `books/`, reading places in `progress.json`.
public struct Library: Sendable {
    public struct Place: Codable, Equatable, Sendable {
        public var position: Position
        public var fraction: Double
        public var updated: Date

        public init(position: Position, fraction: Double, updated: Date) {
            self.position = position
            self.fraction = fraction
            self.updated = updated
        }
    }

    public struct Progress: Codable, Equatable, Sendable {
        public var wpm = 300
        public var places: [String: Place] = [:]
        /// Optional so a file from v1, which lacks the key, still decodes.
        public var minimapHidden: Bool?
        public init() {}
    }

    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public static var standard: Library {
        if let home = ProcessInfo.processInfo.environment["SPEEDREADER_HOME"] {
            return Library(root: URL(filePath: home, directoryHint: .isDirectory))
        }
        return Library(root: URL.applicationSupportDirectory.appending(path: "SpeedReader", directoryHint: .isDirectory))
    }

    /// Every readable book. A damaged pack is skipped rather than blocking the rest.
    public func books() -> [BookInfo] {
        let dir = root.appending(path: "books")
        let found = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return found.compactMap {
            guard let data = try? Data(contentsOf: $0.appending(path: "book.json")) else { return nil }
            return try? JSONDecoder().decode(BookInfo.self, from: data)
        }
        .filter { !$0.chapters.isEmpty }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public func chapter(_ index: Int, of book: BookInfo) throws -> Chapter {
        let file = root.appending(path: "books/\(book.id)/chapters/\(String(format: "%04d", index)).json")
        return try JSONDecoder().decode(Chapter.self, from: Data(contentsOf: file))
    }

    private var progressFile: URL { root.appending(path: "progress.json") }

    public func loadProgress() -> Progress {
        guard let data = try? Data(contentsOf: progressFile) else { return Progress() }
        if let progress = try? JSONDecoder().decode(Progress.self, from: data) { return progress }
        // Unreadable: keep a copy instead of overwriting someone's places.
        try? data.write(to: root.appending(path: "progress.damaged.json"))
        return Progress()
    }

    public func save(_ progress: Progress) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(progress).write(to: progressFile, options: .atomic)
    }
}
