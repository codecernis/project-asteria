import AppKit
import PlayerCore

extension SelfTest {
    /// Places saved against `--before` (packs made with the cleaner off) must
    /// land in the same paragraph of the current packs.
    static func reimport(_ model: AppModel) async -> Bool {
        guard let before = value("--before").map({ Library(root: URL(filePath: $0)) }) else { return false }
        func letters(_ chapter: Chapter, _ p: Int) -> String {
            let text = chapter.tokens[chapter.range(ofParagraph: p)].map(\.text).joined(separator: " ")
            return String(text.lowercased().unicodeScalars.filter { $0.properties.isAlphabetic })
        }
        var ok = !model.books.isEmpty
        for book in model.books {
            guard let old = before.books().first(where: { $0.id == book.id }) else { return false }
            var cache: [Int: Chapter] = [:]
            let load = { (i: Int) -> Chapter? in
                if cache[i] == nil { cache[i] = try? model.library.chapter(i, of: book) }
                return cache[i]
            }
            var (same, shifted, moved, gone, wrong) = (0, 0, 0, 0, 0)
            for c in stride(from: 0, to: old.chapters.count, by: max(old.chapters.count / 60, 1)) {
                guard let chapter = try? before.chapter(c, of: old) else { return false }
                cache = cache.filter { abs($0.key - c) < 8 }
                for token in stride(from: 0, to: chapter.tokens.count, by: 97) where chapter.tokens[token].tag != .pause {
                    let place = Position(chapter: c, in: chapter, token: token)
                    let wanted = letters(chapter, place.paragraph)
                    guard !wanted.isEmpty, let found = place.resolve(in: book, load: load), let now = load(found.chapter) else { continue }
                    let p = now.tokens[found.token].paragraph
                    if letters(now, p) == wanted {
                        same += 1
                        // Such as a footnote digit that was glued to it.
                        let word = now.tokens[found.token].text
                        if word != chapter.tokens[token].text {
                            shifted += 1
                            print("    cleaned word: ch \(c) ¶\(p) \"\(chapter.tokens[token].text)\" -> \"\(word)\" in \"\(now.tokens[now.range(ofParagraph: p)].map(\.text).joined(separator: " ").suffix(90))\"")
                        }
                        if found.chapter != c || p != place.paragraph { moved += 1 }
                    } else if now.paragraphs.indices.contains(where: { letters(now, $0) == wanted }) {
                        wrong += 1
                        if wrong < 4 { print("    wrong: ch \(c) ¶\(place.paragraph) \(place.context.prefix(8)) -> \(now.tokens[found.token].text)") }
                    } else {
                        gone += 1
                    }
                }
            }
            print("  \(book.title): \(same) places in the same paragraph (\(shifted) where the word itself was cleaned, \(moved) had moved), \(wrong) wrong, \(gone) in text the cleaner removes or rewrites")
            ok = ok && wrong == 0 && same > 500
        }
        return ok
    }
}
