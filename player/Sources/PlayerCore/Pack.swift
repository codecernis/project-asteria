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
        // Nearly every word is "normal", and the general enum decoding costs a fifth of opening a long chapter.
        let name = try c.decode(String.self)
        if name == "normal" {
            tag = .normal
        } else if let known = Tag(rawValue: name) {
            tag = known
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "unknown tag \(name)")
        }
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
    /// The EPUB it was imported from ("source_path"), when the compiler recorded it.
    public let source: String?

    enum Keys: String, CodingKey {
        case format_version, id, title, author, chapters, source_path
    }

    public init(id: String, title: String, author: String, chapters: [ChapterInfo], source: String? = nil) {
        self.id = id
        self.title = title
        self.author = author
        self.chapters = chapters
        self.source = source
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        try checkVersion(c.decode(Int.self, forKey: .format_version), decoder)
        self.init(
            id: try c.decode(String.self, forKey: .id), title: try c.decode(String.self, forKey: .title),
            author: try c.decode(String.self, forKey: .author),
            chapters: try c.decode([ChapterInfo].self, forKey: .chapters),
            source: try c.decodeIfPresent(String.self, forKey: .source_path))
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

/// Everything on disk: packs in the books folder, reading places in `progress.json`.
public struct Library: Sendable {
    public struct Place: Codable, Equatable, Sendable {
        public var position: Position
        public var fraction: Double
        public var updated: Date
        /// This book's own speed. nil in v1.1 files, which use `Progress.wpm`.
        public var wpm: Int?

        public init(position: Position, fraction: Double, updated: Date, wpm: Int? = nil) {
            self.position = position
            self.fraction = fraction
            self.updated = updated
            self.wpm = wpm
        }
    }

    public struct Progress: Codable, Equatable, Sendable {
        /// Only the v1.1 speed now, for books without their own.
        public var wpm = 300
        public var places: [String: Place] = [:]
        /// Optional so a file from v1, which lacks the key, still decodes.
        public var minimapHidden: Bool?
        public init() {}
    }

    public let root: URL
    /// Where the packs are: `library-folder` if it names one, else `books/` in the home.
    public private(set) var booksFolder: URL

    public init(root: URL) {
        self.root = root
        booksFolder = Self.customFolder(in: root) ?? Self.defaultFolder(in: root)
    }

    private static func defaultFolder(in root: URL) -> URL { root.appending(path: "books", directoryHint: .isDirectory) }

    /// Where the packs go when no other folder is chosen.
    public var defaultFolder: URL { Self.defaultFolder(in: root) }

    /// Whether `url` is `folder` or lies within it, once symlinks are resolved.
    public static func isInside(_ url: URL, _ folder: URL) -> Bool {
        let (a, b) = (resolved(url).pathComponents, resolved(folder).pathComponents)
        return a.count >= b.count && Array(a.prefix(b.count)) == b
    }

    /// Symlinks resolved as far as the path exists: `/tmp/new` is `/private/tmp/new` before `new` is made.
    private static func resolved(_ url: URL) -> URL {
        var rest: [String] = []
        var base = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: base.path), base.path != "/" {
            rest.insert(base.lastPathComponent, at: 0)
            base = base.deletingLastPathComponent()
        }
        return rest.reduce(base.resolvingSymlinksInPath()) { $0.appending(path: $1) }
    }

    /// A blank or absent file means no custom folder.
    private static func customFolder(in root: URL) -> URL? {
        guard let text = try? String(contentsOf: root.appending(path: "library-folder"), encoding: .utf8) else { return nil }
        let path = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : URL(filePath: path, directoryHint: .isDirectory)
    }

    public static var standard: Library {
        if let home = ProcessInfo.processInfo.environment["SPEEDREADER_HOME"] {
            return Library(root: URL(filePath: home, directoryHint: .isDirectory))
        }
        return Library(root: URL.applicationSupportDirectory.appending(path: "SpeedReader", directoryHint: .isDirectory))
    }

    public enum Access: Equatable, Sendable { case ready, readOnly, missing }

    /// Whether the books folder can be used. A fresh home has no folder yet and is fine.
    public var access: Access {
        guard FileManager.default.fileExists(atPath: booksFolder.path) else {
            let known = Self.customFolder(in: root) != nil || !loadProgress().places.isEmpty
            return known ? .missing : .ready
        }
        return FileManager.default.isWritableFile(atPath: booksFolder.path) ? .ready : .readOnly
    }

    /// nil goes back to the default.
    public mutating func setBooksFolder(_ url: URL?) throws {
        let file = root.appending(path: "library-folder")
        if let url {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try Data(url.path.utf8).write(to: file, options: .atomic)
        } else if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        booksFolder = url ?? Self.defaultFolder(in: root)
    }

    public func packFolder(of id: String) -> URL { booksFolder.appending(path: id, directoryHint: .isDirectory) }

    public func cover(of id: String) -> URL? {
        let file = packFolder(of: id).appending(path: "cover.jpg")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// Every readable book. A damaged pack is skipped rather than blocking the rest.
    public func books() -> [BookInfo] {
        let found = (try? FileManager.default.contentsOfDirectory(
            at: booksFolder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        // Each pass writes its own slot, so the passes never share one.
        var slots = [BookInfo?](repeating: nil, count: found.count)
        slots.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: found.count) { i in
                guard let data = try? Data(contentsOf: found[i].appending(path: "book.json")) else { return }
                // A folder copied in Finder holds another book's id, and deleting it would delete the other.
                let book = try? JSONDecoder().decode(BookInfo.self, from: data)
                out[i] = book?.id == found[i].lastPathComponent ? book : nil
            }
        }
        return slots.compactMap { $0 }
            .filter { !$0.chapters.isEmpty }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public func chapter(_ index: Int, of book: BookInfo) throws -> Chapter {
        let file = packFolder(of: book.id).appending(path: "chapters/\(String(format: "%04d", index)).json")
        return try JSONDecoder().decode(Chapter.self, from: Data(contentsOf: file))
    }

    /// The first word of a chapter, for jumping there from the chapter list.
    public func start(ofChapter index: Int, of book: BookInfo) -> Place? {
        guard book.chapters.indices.contains(index), let c = try? chapter(index, of: book) else { return nil }
        return Place(
            position: Position(chapter: index, in: c, token: 0), fraction: book.fraction(chapter: index, within: 0),
            updated: .now)
    }

    private var settingsFile: URL { root.appending(path: "settings.json") }

    public func settings() -> Settings {
        guard let data = try? Data(contentsOf: settingsFile) else { return Settings() }
        if let settings = try? JSONDecoder().decode(Settings.self, from: data) { return settings }
        // Unreadable: keep a copy instead of overwriting someone's choices.
        try? data.write(to: root.appending(path: "settings.damaged.json"))
        return Settings()
    }

    public func save(_ settings: Settings) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: settingsFile, options: .atomic)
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
