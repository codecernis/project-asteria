import AppKit
import PlayerCore

extension SelfTest {
    /// Draw 1,000 words with the app's own view and find the red pixels.
    static func anchor(_ model: AppModel) async -> Bool {
        guard openBook(model) else { return false }
        let (before, size) = (model.minimapVisible, model.wordView.textScale)
        var ok = true
        for visible in [true, false] {
            if model.minimapVisible != visible { model.toggleMinimap() }
            await wait(0.5)  // for the reader screen to be laid out
            // One x for each layout, whatever the text size.
            var targets: Set<CGFloat> = []
            for scale in [1, 0.6, 1.6] as [CGFloat] {
                model.wordView.textScale = scale
                print(String(format: "minimap %@, text %.0f pt: ", visible ? "on" : "off", model.wordView.fontSize), terminator: "")
                ok = anchorHolds(model) && ok
                targets.insert(model.wordView.anchorX)
            }
            ok = ok && targets.count == 1
        }
        if model.minimapVisible != before { model.toggleMinimap() }
        model.wordView.textScale = size
        return ok
    }

    static func anchorHolds(_ model: AppModel) -> Bool {
        guard let reader = model.reader else { return false }
        reader.jumpChapter(by: -reader.chapterIndex, 0)
        let view = model.wordView
        view.layoutSubtreeIfNeeded()
        guard view.bounds.width > 100 else { return false }
        // Finer than the screen, so thin serifs aren't lost to anti-aliasing.
        let detail = 4.0
        var centres: [Double] = []
        var planned: Set<String> = []
        var strings: [String] = []
        var anchors: [String: Int] = [:]
        while centres.count < 1000, reader.chapterIndex < 5 {
            for token in reader.chapter.tokens where ![.pause, .card].contains(token.tag) && centres.count < 1000 {
                guard token.text.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains) else { continue }
                view.token = token
                guard let image = picture(of: view, detail: detail), let centre = redCentre(image).map({ $0 / detail }) else {
                    print("no red letter in \(token.text)")
                    return false
                }
                centres.append(centre)
                strings.append(token.text)
                anchors[token.text] = token.anchor
                planned.insert(String(format: "%.1f", view.anchorX))
            }
            reader.jumpChapter(by: 1, 0)
        }
        guard !centres.isEmpty else { return false }
        let target = view.anchorX
        let (low, high) = (centres.min()!, centres.max()!)
        let off = centres.map { abs($0 - target) }.max()!
        let worst = strings[centres.firstIndex { abs($0 - target) == off }!]
        print(String(
            format: "%d words: target x %.1f pt, measured %.2f to %.2f, furthest %.2f pt (%@), %d target position(s)",
            centres.count, target, low, high, off, worst as NSString, planned.count))
        if args.contains("--letters") {
            var by: [String: [Double]] = [:]
            for (text, x) in zip(strings, centres) {
                let t = Token(text: text, anchor: anchors[text]!)
                by[(text as NSString).substring(with: t.anchorRange), default: []].append(x - target)
            }
            for (letter, d) in by.sorted(by: { $0.key < $1.key }) {
                print(String(format: "  %@  n=%d  %.2f to %.2f", letter, d.count, d.min()!, d.max()!))
            }
        }
        return centres.count == 1000 && planned.count == 1 && off < 0.1
    }

    static func picture(of view: NSView, detail: Double) -> NSBitmapImageRep? {
        let (w, h) = (Int(view.bounds.width * detail), Int(view.bounds.height * detail))
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        image?.size = view.bounds.size
        if let image { view.cacheDisplay(in: view.bounds, to: image) }
        return image
    }

    /// Middle of the red letter in image pixels, its edges placed within a
    /// pixel by how strongly the edge columns are tinted.
    static func redCentre(_ image: NSBitmapImageRep) -> Double? {
        guard let data = image.bitmapData else { return nil }
        let (w, h, row, px) = (image.pixelsWide, image.pixelsHigh, image.bytesPerRow, image.samplesPerPixel)
        var columns = [Int](repeating: 0, count: w)
        for y in h / 4..<h * 3 / 5 {
            for x in w / 5..<w * 3 / 4 {
                let p = data + y * row + x * px
                // Only the anchor is much more red than green, by 104. A scene title's yellow is by 23, and the page not at all.
                columns[x] = max(columns[x], Int(p[0]) - Int(p[1]) - 24)
            }
        }
        guard let peak = columns.max(), peak > 40 else { return nil }
        let strong = Int(Double(peak) * 0.35)
        guard let l = columns.firstIndex(where: { $0 >= strong }), let r = columns.lastIndex(where: { $0 >= strong }) else { return nil }
        func partial(_ x: Int) -> Double {
            columns.indices.contains(x) ? min(max(Double(columns[x]) / Double(peak), 0), 1) : 0
        }
        let left = Double(l) + (1 - partial(l)) - partial(l - 1)
        let right = Double(r) + partial(r) + partial(r + 1)
        return (left + right) / 2
    }
}
