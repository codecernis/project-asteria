// What macOS makes of each word: "face size word from to" a line in, tabs between, and the word's width and the
// middle of its anchor letter's ink out. `scripts/compare-words` checks the Rust drawing against it.
import AppKit

_ = NSApplication.shared
let designs: [String: NSFontDescriptor.SystemDesign] = ["serif": .serif, "sans": .default, "rounded": .rounded]
var fonts: [String: NSFont] = [:]
while let line = readLine() {
    let part = line.utf8.split(separator: 9).map { String(decoding: $0, as: UTF8.self) } // by bytes: a mark would join the tab
    let size = CGFloat(Double(part[1])!)
    let key = part[0] + part[1]
    let font = fonts[key] ?? {
        let system = NSFont.systemFont(ofSize: size, weight: .medium)
        return NSFont(descriptor: system.fontDescriptor.withDesign(designs[part[0]]!)!, size: size)!
    }()
    fonts[key] = font
    // The same steps as `WordLayout` in the app.
    let range = NSRange(location: Int(part[3])!, length: Int(part[4])! - Int(part[3])!)
    let text = NSMutableAttributedString(string: part[2], attributes: [.font: font, .ligature: 0, .foregroundColor: NSColor.white])
    text.addAttribute(.foregroundColor, value: NSColor.red, range: range)
    let run = CTLineCreateWithAttributedString(text)
    var ink = CGRect.null
    for piece in CTLineGetGlyphRuns(run) as! [CTRun] {
        let r = CTRunGetStringRange(piece)
        if r.location < range.upperBound, r.location + r.length > range.location {
            ink = ink.union(CTRunGetImageBounds(piece, nil, CFRange()))
        }
    }
    let start = CTLineGetOffsetForStringIndex(run, range.location, nil)
    let middle = ink.isNull || ink.isEmpty ? start : ink.midX
    print(CTLineGetTypographicBounds(run, nil, nil, nil), middle, font.xHeight, separator: "\t")
}
