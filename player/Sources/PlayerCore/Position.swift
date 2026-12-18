import Foundation

/// A reading place that survives the book being imported again after the
/// cleaner changed: indices first, then the paragraph's hash, then its words.
public struct Position: Codable, Equatable, Sendable {
    public var chapter: Int
    public var chapterTitle: String
    public var paragraph: Int
    /// Tokens into the paragraph.
    public var word: Int
    public var hash: String
    /// The paragraph's first words, for when its text was edited.
    public var context: [String]

    public init(chapter index: Int, in chapter: Chapter, token: Int) {
        let p = chapter.tokens[token].paragraph
        self.chapter = index
        chapterTitle = chapter.title
        paragraph = p
        word = token - chapter.paragraphs[p].start
        hash = chapter.paragraphs[p].hash
        context = Self.words(in: chapter, paragraph: p)
    }

    static func words(in chapter: Chapter, paragraph p: Int) -> [String] {
        chapter.tokens[chapter.range(ofParagraph: p)].prefix(40)
            .flatMap { $0.text.lowercased().split { !$0.isLetter && !$0.isNumber } }
            .map(String.init)
    }

    /// Where this place is now. `load` returns nil for a chapter that can't be read.
    public func resolve(in book: BookInfo, load: (Int) -> Chapter?) -> (chapter: Int, token: Int)? {
        let count = book.chapters.count
        guard count > 0 else { return nil }
        // These come from a file that can be edited by hand: keep the nearest real place.
        let chapter = min(max(self.chapter, 0), count - 1)
        let paragraph = min(max(self.paragraph, 0), Int(Int32.max))
        // Chapters worth searching: the same title (nearest first), then the neighbours.
        var order = book.chapters.indices.filter { book.chapters[$0].title == chapterTitle }
            .sorted { abs($0 - chapter) < abs($1 - chapter) }
        for step in [0, -1, 1, -2, 2, -3, 3] where book.chapters.indices.contains(chapter + step) {
            if !order.contains(chapter + step) { order.append(chapter + step) }
        }
        var loaded: [Int: Chapter] = [:]
        for index in order.prefix(10) {
            guard let c = load(index) else { continue }
            loaded[index] = c
            guard canMatch(in: c) else { continue }
            let same = c.paragraphs.indices.filter { c.paragraphs[$0].hash == hash }
            if let p = same.min(by: { abs($0 - paragraph) < abs($1 - paragraph) }) {
                return (index, token(in: c, paragraph: p))
            }
        }
        var best: (score: Double, distance: Int, chapter: Int, paragraph: Int)?
        for index in order {
            guard let c = loaded[index], canMatch(in: c) else { continue }
            for p in c.paragraphs.indices {
                let score = similarity(Self.words(in: c, paragraph: p))
                guard score >= 0.5 else { continue }
                let distance = abs(index - chapter) * 10_000 + abs(p - paragraph)
                if best.map({ (score, -distance) > ($0.score, -$0.distance) }) ?? true {
                    best = (score, distance, index, p)
                }
            }
        }
        if let best, let c = loaded[best.chapter] {
            return (best.chapter, token(in: c, paragraph: best.paragraph))
        }
        // Nothing matches: the nearest place that exists.
        let index = order.first { loaded[$0] != nil } ?? chapter
        guard let c = loaded[index] ?? load(index) else { return nil }
        return (index, token(in: c, paragraph: min(paragraph, c.paragraphs.count - 1)))
    }

    /// A short line such as “Yes.” proves nothing in another chapter.
    private func canMatch(in c: Chapter) -> Bool {
        context.count >= 4 || c.title == chapterTitle
    }

    private func token(in c: Chapter, paragraph p: Int) -> Int {
        let range = c.range(ofParagraph: p)
        return range.lowerBound + min(max(word, 0), range.count - 1)
    }

    /// Shared words over all words, 0 to 1.
    private func similarity(_ other: [String]) -> Double {
        guard !context.isEmpty, !other.isEmpty else { return 0 }
        var bag: [String: Int] = [:]
        for w in context { bag[w, default: 0] += 1 }
        var shared = 0
        for w in other where bag[w, default: 0] > 0 {
            bag[w]! -= 1
            shared += 1
        }
        return 2 * Double(shared) / Double(context.count + other.count)
    }
}
