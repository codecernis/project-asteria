// Prints what the Swift rules make of every book in a library, for `scripts/compare-rules` to hold against the Rust
// rules' own print (`crates/core/examples/compare.rs`). Numbers are printed as their bits: near enough isn't the same.
import Foundation
import PlayerCore

let home = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
let library = Library(root: home)
/// One book's id, or "rest" for what isn't about a book.
let only = CommandLine.arguments[2]
var out = [UInt8]()

func line(_ parts: String...) {
    out += parts.joined(separator: " ").utf8
    out.append(10)
    if out.count > 1 << 20 { flush() }
}
func flush() {
    FileHandle.standardOutput.write(Data(out))
    out.removeAll(keepingCapacity: true)
}
func bits(_ x: Double) -> String { String(x.bitPattern, radix: 16) }
func place(_ p: Position) -> String {
    ([p.chapter, p.paragraph, p.word].map(String.init) + [p.hash, p.chapterTitle] + p.context).joined(separator: "|")
}
struct Hash {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    mutating func add(_ x: Double) { h = (h ^ x.bitPattern) &* 0x100_0000_01b3 }
}

for book in library.books() where book.id == only {
    line("book", book.id, book.title, String(book.chapters.count))
    var cache: [Int: Chapter] = [:]
    let load: (Int) -> Chapter? = { i in
        if let c = cache[i] { return c }
        if cache.count > 40 { cache = [:] }
        cache[i] = try? library.chapter(i, of: book)
        return cache[i]
    }
    // Every word, played from the first to the last at its exact time.
    let r = Reader(book: book, wpm: 400, load: load)!
    r.play(0)
    var n = 0
    while r.playing {
        let bytes = r.token.text.utf8
        let range = Range(r.token.anchorRange, in: r.token.text)!
        let anchor = [range.lowerBound, range.upperBound].map { String(bytes.distance(from: bytes.startIndex, to: $0)) }
        line(String(r.chapterIndex), String(r.index), bits(r.deadline), anchor[0], anchor[1], r.blank(at: r.deadline - 0.12) ? "blank" : "-")
        if n % 97 == 0 { line("left", bits(r.chapterFraction), bits(r.bookFraction), bits(r.secondsLeftInChapter), bits(r.secondsLeftInBook)) }
        n += 1
        r.tick(r.deadline)
    }
    line("end", String(r.chapterIndex), String(r.index), String(n), r.atEnd ? "end" : "-")

    for i in book.chapters.indices {
        let c = load(i)!
        // The other pacings, and the map.
        for pacing in [Pacing(pauses: .short, cards: .shorter), Pacing(pauses: .long, cards: .longer)] {
            var h = Hash()
            for t in c.paced(pacing).tokens { h.add(t.weight) }
            line("paced", String(i), String(h.h, radix: 16))
        }
        let map = MinimapLayout(chapter: c, width: 110)
        var h = Hash()
        for t in c.tokens.indices { for r in map.rects(ofToken: t) + [map.band(ofToken: t)] { for x in [r.minX, r.minY, r.width, r.height] { h.add(x) } } }
        line("map", String(i), bits(map.height), String(h.h, radix: 16))
        // Places: every 60th word, saved and found again.
        for t in stride(from: 0, to: c.tokens.count, by: 60) {
            let p = Position(chapter: i, in: c, token: t)
            let at = p.resolve(in: book, load: load)!
            line("place", place(p), String(at.chapter), String(at.token))
        }
        // One that moved: another chapter's number, and a paragraph whose text was edited.
        if i % 5 == 0 {
            var p = Position(chapter: i, in: c, token: c.tokens.count / 2)
            p.chapter = i + 2
            p.hash = "edited"
            let at = p.resolve(in: book, load: load)!
            line("moved", String(at.chapter), String(at.token))
        }
        // Sentence jumps, there and back.
        if i % 7 == 0 {
            let r = Reader(book: book, wpm: 400, load: load)!
            r.go(toChapter: i)
            var steps = 0
            while r.chapterIndex == i, steps < 5000 {
                let was = r.index
                r.skip(0)
                if r.index == was, r.chapterIndex == i { break }
                line("skip", String(r.chapterIndex), String(r.index))
                steps += 1
            }
            for _ in 0..<min(steps + 2, 400) {
                r.rewind(0)
                line("rewind", String(r.chapterIndex), String(r.index))
            }
            r.jumpChapter(by: 1, 0)
            line("next", String(r.chapterIndex), String(r.index))
            r.jumpChapter(by: -1, 0)
            line("previous", String(r.chapterIndex), String(r.index))
            r.goBack()
            line("back", String(r.chapterIndex), String(r.index))
        }
    }
    let titles = book.chapters.map(\.title)
    for query in ["1", "12", "100", "the", "chapter 5", "episode", "’", "é", "(3)", "zzz"] {
        line("find", query, ChapterFilter.matches(query, in: titles).map(String.init).joined(separator: ","))
    }
}
if only == "rest" {
line("books", library.books().map(\.title).joined(separator: "|"))
for name in ["", "a", "Épée", "诡秘之主", "lord-of-the-mysteries-b6587d"] { line("hash", String(stableHash(name), radix: 16)) }
let files = WatchState.scan(home.appending(path: "watched")) ?? [:]
for name in files.keys.sorted() { line("file", name, files[name]!) }
for t in Sample.chapter.tokens { line("sample", t.text, String(t.anchor), bits(t.weight), String(t.sentence)) }
}
flush()
