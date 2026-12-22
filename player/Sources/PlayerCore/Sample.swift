/// A few made-up lines for Settings to read out, timed as the importer would.
public enum Sample {
    static let text = "The gate opened, slowly, onto the same quiet street. No one was there. “You're late,” said the lamp. She had not expected it to talk; lamps rarely did. Extraordinary, she thought, and went home."

    public static let chapter: Chapter = {
        var tokens: [Token] = []
        var sentence = 0
        for word in text.split(separator: " ").map(String.init) {
            let core = word.filter { !"“”".contains($0) }
            let rest: Double =
                switch core.last {
                case ".": 2.2
                case ";": 1.8
                case ",": 1.5
                default: 1
                }
            let places = Array(word.unicodeScalars).indices.filter { Array(word.unicodeScalars)[$0].properties.isAlphabetic }
            let anchor = places.isEmpty ? 0 : places[places.count < 2 ? 0 : min((places.count + 2) / 4, 4)]
            tokens.append(Token(text: word, anchor: anchor, weight: Pacing.lengthFactor(word) * rest, sentence: sentence))
            if core.last == "." { sentence += 1 }
        }
        tokens.append(Token(text: "", tag: .pause, weight: 4, sentence: sentence))
        return Chapter(title: "Sample", paragraphs: [Paragraph(start: 0, hash: "")], tokens: tokens)
    }()

    public static func reader(wpm: Int, pacing: Pacing, ramp: Bool) -> Reader? {
        let info = BookInfo(id: "sample", title: "Sample", author: "", chapters: [.init(title: "Sample", words: chapter.tokens.count, weight: 1)])
        let reader = Reader(book: info, wpm: wpm) { $0 == 0 ? chapter : nil }
        reader?.pacing = pacing
        reader?.rampEnabled = ramp
        return reader
    }
}
