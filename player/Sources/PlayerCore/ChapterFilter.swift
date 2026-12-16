import Foundation

/// The chapter search: which chapters a typed query finds, best first.
public enum ChapterFilter {
    /// Indices into `titles`. Blank gives all of them. A number gives that
    /// chapter, then numbers it begins (12, 120 to 129), then titles
    /// containing it. Words must all appear in a title, in any order.
    public static func matches(_ query: String, in titles: [String]) -> [Int] {
        let words = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return Array(titles.indices) }
        var found: [Int] = []
        var taken = Set<Int>()
        if words.count == 1, let n = Int(words[0]), n > 0, !titles.isEmpty, words[0].allSatisfy(\.isASCII) {
            // The exact chapter first, then the longer numbers in order.
            let digits = String(n)
            let numbers = (1...titles.count).filter { $0 != n && String($0).hasPrefix(digits) }
            for number in (n <= titles.count ? [n] : []) + numbers {
                found.append(number - 1)
                taken.insert(number - 1)
            }
        }
        for (i, title) in titles.enumerated() where !taken.contains(i) {
            let folded = fold(title)
            if words.allSatisfy({ folded.contains($0) }) { found.append(i) }
        }
        return found
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
