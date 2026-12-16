import Foundation

/// The chapter search: which chapters a typed query finds, best first.
public enum ChapterFilter {
    /// Indices into `titles`. Blank gives all of them. A number gives
    /// titles that say it, that row, rows it begins (120 to 129), then titles
    /// containing it. Words must all appear in a title, in any order.
    public static func matches(_ query: String, in titles: [String]) -> [Int] {
        let words = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return Array(titles.indices) }
        var found: [Int] = []
        var taken = Set<Int>()
        if words.count == 1, let n = Int(words[0]), n > 0, !titles.isEmpty, words[0].allSatisfy(\.isASCII) {
            // A prologue puts "Chapter 12" on row 13, so a title's own number
            // wins. Its first one only: "Chapter 1414: In Modern Day (12)" isn't 12.
            let digits = String(n)
            let named = titles.indices.filter {
                titles[$0].contains(digits) && titles[$0].split(whereSeparator: { !$0.isNumber }).first.map { $0 == digits } == true
            }
            let rows = (1...titles.count).filter { String($0).hasPrefix(digits) }.map { $0 - 1 }
            for i in named + rows where taken.insert(i).inserted { found.append(i) }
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
