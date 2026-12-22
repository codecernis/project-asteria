import PlayerCore
import SwiftUI

struct ReaderView: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            reading
            if model.minimapVisible { strip }
        }
        .overlay {
            // Each in a container of its own, so its animation can't reach the page.
            ZStack {
                if model.zoomVisible {
                    ZStack {
                        Color.black.opacity(0.35).allowsHitTesting(false)
                        ZoomHost(view: model.zoomView)
                            .frame(width: model.zoomSize.width, height: model.zoomSize.height)
                            .panelShadow()
                    }
                    .transition(Motion.arrive())
                }
            }
            .animation(Motion.settle, value: model.zoomVisible)
        }
        .overlay {
            ZStack {
                if model.chapterListVisible { ChapterList(model: model).transition(Motion.arrive(scale: 0.98)) }
            }
            .animation(Motion.settle, value: model.chapterListVisible)
        }
        .ignoresSafeArea()
    }

    /// The title bar swallows clicks in its top 28 pt, so the strip starts below it.
    private var strip: some View {
        VStack(spacing: 0) {
            Color(\.mantle).frame(height: 28)
            MinimapHost(view: model.minimapView)
        }
        .frame(width: 110)
        .opacity(model.minimapOpacity)
        .animation(.easeOut(duration: 0.2), value: model.playing)
    }

    private var reading: some View {
        GeometryReader { g in
            ZStack {
                WordViewHost(view: model.wordView)
                card(in: g.size)
                VStack(spacing: 0) {
                    // Level with the traffic lights.
                    Text(model.chapterTitle).font(.callout).lineLimit(1)
                        .foregroundStyle(Color(\.subtext)).frame(height: 28).padding(.horizontal, 80)
                        .opacity(model.chromeOpacity)
                    Spacer()
                    footer
                }
                if model.finished, !model.playing {
                    EndPage(model: model).transition(Motion.arrive(from: 10))
                } else if let peek = model.peek, model.token?.tag != .card {
                    paragraph(peek, in: g.size).transition(.asymmetric(insertion: Motion.pass(from: 6), removal: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.playing)
        }
    }

    /// Arrives softly and leaves at once: the next word is already where it was.
    private func card(in size: CGSize) -> some View {
        ZStack {
            if let token = model.token, token.tag == .card {
                CardView(model: model, text: token.text, lift: size.height * 0.16)
                    .frame(maxWidth: min(size.width - 80, 620), maxHeight: size.height - 150)
                    .transition(Motion.arrive(scale: 0.98))
            }
        }
        .animation(Motion.settle, value: model.token?.tag == .card)
    }

    /// The text around the word, below its lower guide line and starting where the line does.
    private func paragraph(_ peek: [AttributedString], in size: CGSize) -> some View {
        ViewThatFits(in: .vertical) {
            ForEach(Array(peek.enumerated()), id: \.offset) { _, text in
                Text(text).fixedSize(horizontal: false, vertical: true)
            }
            // Not even the paragraph alone fits.
            Text(peek.last!)
        }
        .font(.system(size: 15, design: Theme.design(model.settings.font))).lineSpacing(5)
        .frame(maxWidth: min(640, size.width * WordView.column.width), maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, size.width * WordView.column.start)
        .padding(.top, size.height * 0.42 + model.wordSize(in: size) * 1.05 + 22)
        .padding(.bottom, model.settings.keyHints ? 104 : 56)
    }

    // MARK: The bottom

    private var footer: some View {
        VStack(spacing: 10) {
            if !model.playing {
                VStack(spacing: 10) {
                    if let notice {
                        Text(notice).font(.callout).foregroundStyle(Color(\.text))
                            .padding(.horizontal, 14).padding(.vertical, 6).background(Color(\.surface), in: .capsule)
                    }
                    if model.settings.keyHints { KeyHints(canGoBack: model.canGoBack) }
                }
                .transition(.opacity)
            }
            HStack(spacing: 16) {
                timeLeft.opacity(model.chromeOpacity)
                Spacer(minLength: 0)
                if !model.playing { place }
                Spacer(minLength: 0)
                wpm.opacity(model.speedChanged ? 1 : model.chromeOpacity)
                    .animation(Motion.fade, value: model.speedChanged)
            }
            .font(.callout.monospacedDigit()).foregroundStyle(Color(\.subtext))
            ProgressLine(fraction: model.chapterFraction, height: 2).opacity(model.chromeOpacity)
        }
        .padding(.horizontal, 20).padding(.bottom, 10)
    }

    /// Why it stopped by itself.
    private var notice: String? {
        switch model.stop {
        case .chapterEnd: "End of the chapter. Space reads on."
        case .idle: "No key for a while, so reading stopped here. b goes back to the last one."
        case nil: nil
        }
    }

    private var place: some View {
        ViewThatFits(in: .horizontal) {
            Text(model.bookPlace.long).fixedSize()
            Text(model.bookPlace.short).fixedSize()
            Color.clear.frame(width: 0, height: 0)
        }
        .foregroundStyle(Color(\.faint))
    }

    private var timeLeft: some View { Text(model.finished ? "The end" : model.timeLeft).lineLimit(1).fixedSize() }
    private var wpm: some View {
        // Half the speed while Space is held; 325 gives 162.5.
        Text(model.slowed ? "\(String(format: "%g", Double(model.wpm) / 2)) wpm, half speed" : "\(model.wpm) wpm").lineLimit(1).fixedSize()
            .contentTransition(.numericText(value: Double(model.wpm)))
            .animation(Motion.snap, value: model.wpm)
    }
}

/// The keys, drawn as keys, in as many rows as they need.
struct KeyHints: View {
    let canGoBack: Bool

    private typealias Hint = (keys: [String], does: String)
    private var first: [Hint] {
        [(["space"], "read"), (["←", "→"], "speed"), (["t"], "chapters"), (["m"], "map")]
            + (canGoBack ? [(["b"], "back")] : []) + [(["esc"], "library")]
    }
    private let second: [Hint] = [(["[", "]"], "sentence"), (["j", "k"], "word"), (["h", "l"], "chapter"), (["↑", "↓"], "size"), (["return"], "pause")]

    var body: some View {
        VStack(spacing: 6) {
            row(first)
            row(second)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ hints: [Hint]) -> some View {
        ViewThatFits(in: .horizontal) {
            line(hints, gap: 18)
            line(hints, gap: 10)
            line(Array(hints.prefix(4)), gap: 10)
        }
    }

    private func line(_ hints: [Hint], gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            ForEach(hints, id: \.does) { hint in
                HStack(spacing: 4) {
                    ForEach(hint.keys, id: \.self) { key in
                        Text(key).font(.system(size: 11, weight: .medium)).foregroundStyle(Color(\.subtext))
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                            .background(Color(\.surface), in: .rect(cornerRadius: 4))
                    }
                    Text(hint.does).font(.system(size: 12)).foregroundStyle(Color(\.faint)).padding(.leading, 2)
                }
            }
        }
        .fixedSize()
    }
}

/// The last page of a book.
struct EndPage: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            if let book = model.reader?.book {
                CoverArt(model: model, book: book).frame(width: 100, height: 150).clipShape(.rect(cornerRadius: 6))
                    .panelShadow()
                Text("The end").font(.system(size: 32, weight: .medium, design: .serif)).foregroundStyle(Color(\.text))
                    .padding(.top, 8)
                Text(book.title).font(.callout).foregroundStyle(Color(\.subtext)).lineLimit(2).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 420, maxHeight: .infinity)
        .padding(.bottom, 80)
        .frame(maxWidth: .infinity)
        // Over the guide lines, which have nothing left to guide.
        .background(Color(\.base).padding(.top, 28).padding(.bottom, 104))
    }
}

extension View {
    /// For what floats over the page, and nothing else.
    func panelShadow() -> some View { shadow(color: .black.opacity(0.4), radius: 18, y: 6) }
}

/// A whole status window, with its countdown.
struct CardView: View {
    let model: AppModel
    let text: String
    /// Room left under a card that isn't tall, so it sits where the word does.
    let lift: CGFloat

    private var lines: [String] { text.split(separator: "\n").map(String.init) }

    var body: some View {
        // Big windows step down in size until they fit.
        ViewThatFits(in: .vertical) {
            card(size: 18).padding(.bottom, lift)
            ForEach([18, 15, 12.5, 10.5, 8.5], id: \.self) { card(size: $0) }
        }
    }

    /// `Name: value`, when it's short enough to be a stat and not a sentence.
    static func stat(_ line: String) -> (name: String, value: String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let name = line[..<colon].trimmingCharacters(in: .whitespaces)
        let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return name.isEmpty || value.isEmpty || name.count > 24 ? nil : (name, value)
    }

    /// Wide enough for its longest line, within reason.
    private func width(_ size: CGFloat) -> CGFloat {
        let longest = lines.map(\.count).max() ?? 0
        return min(max(CGFloat(longest) * size * 0.56 + size * 2.8, 360), 620)
    }

    private func card(size: CGFloat) -> some View {
        let lines = lines
        let columns = lines.dropFirst().filter { Self.stat($0) != nil }.count >= 2
        return VStack(alignment: .leading, spacing: size * 0.45) {
            Text(lines.first ?? "").font(.system(size: size * 1.1, weight: .semibold)).foregroundStyle(Color(\.teal))
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: size, verticalSpacing: size * 0.45) {
                ForEach(Array(lines.dropFirst().enumerated()), id: \.offset) { _, line in
                    if columns, let stat = Self.stat(line) {
                        GridRow {
                            Text(stat.name).foregroundStyle(Color(\.subtext)).fixedSize(horizontal: false, vertical: true)
                            Text(stat.value).fontWeight(.medium).foregroundStyle(Color(\.text)).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        GridRow {
                            Text(line).foregroundStyle(Color(\.text)).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .gridCellColumns(2)
                        }
                    }
                }
            }
            .font(.system(size: size).monospacedDigit())
            HStack(spacing: 10) {
                ProgressLine(fraction: model.cardFraction, height: 2, color: \.teal)
                Text(countdown)
                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(Color(\.subtext)).lineLimit(1).fixedSize()
                    .frame(minWidth: 48, alignment: .trailing)
            }
            .padding(.top, size * 0.4)
        }
        .padding(size * 1.4)
        .frame(maxWidth: width(size), alignment: .leading)
        .background(Color(\.mantle), in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(\.teal).opacity(0.5)))
    }

    private var countdown: String {
        if !model.playing { return "paused" }
        if model.waiting { return "space to go on" }
        return model.holding ? "held" : "\(model.cardSeconds)s"
    }
}
