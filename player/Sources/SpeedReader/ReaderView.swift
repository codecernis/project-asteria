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
            if model.zoomVisible {
                ZoomHost(view: model.zoomView)
                    .frame(width: model.zoomSize.width, height: model.zoomSize.height)
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 6)
            }
        }
        .overlay { if model.chapterListVisible { ChapterList(model: model) } }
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
                if let token = model.token, token.tag == .card {
                    CardView(model: model, text: token.text)
                        .frame(maxWidth: min(g.size.width - 80, 620), maxHeight: g.size.height - 150)
                }
                VStack(spacing: 0) {
                    Text(model.chapterTitle).font(.callout).lineLimit(1)
                        .foregroundStyle(Color(\.subtext)).padding(.top, 14).padding(.horizontal, 80)
                    Spacer()
                    footer
                }
                .opacity(model.playing ? 0.45 : 1)
                if let peek = model.peek, model.token?.tag != .card {
                    // Below the word's lower guide line, above the footer.
                    ViewThatFits(in: .vertical) {
                        ForEach(Array(peek.enumerated()), id: \.offset) { _, text in
                            Text(text).fixedSize(horizontal: false, vertical: true)
                        }
                        // Not even the paragraph alone fits.
                        Text(peek.last!)
                    }
                        .font(.system(size: 15, design: .serif)).lineSpacing(5)
                        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .top)
                        .padding(.top, g.size.height * 0.42 + model.wordSize(in: g.size) * 1.05 + 22)
                        .padding(.bottom, 84).padding(.horizontal, 40)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.playing)
        }
    }

    private static let hintLines = ["space  play    ← →  speed    [ ]  sentence    h l  chapter", "j k  word    t  chapters    m  map    esc  library"]
    private static let hint = hintLines.joined(separator: "    ")

    /// The hint shares a row with the stats when it fits, and gets a row of its own when the strip leaves too little room.
    private var footer: some View {
        VStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    timeLeft
                    Spacer()
                    if !model.playing { hint.fixedSize() }
                    Spacer()
                    wpm
                }
                VStack(spacing: 4) {
                    if !model.playing { hintRows.frame(maxWidth: .infinity) }
                    HStack {
                        timeLeft
                        Spacer()
                        wpm
                    }
                }
            }
            .font(.callout.monospacedDigit()).foregroundStyle(Color(\.subtext)).padding(.horizontal, 20)
            ProgressLine(fraction: model.chapterFraction).clipShape(.rect)
        }
    }

    private var timeLeft: some View { Text(model.finished ? "The end" : model.timeLeft).lineLimit(1).fixedSize() }
    private var wpm: some View {
        // Half the speed while Space is held; 325 gives 162.5.
        Text(model.slowed ? "\(String(format: "%g", Double(model.wpm) / 2)) wpm, half speed" : "\(model.wpm) wpm").lineLimit(1).fixedSize()
    }
    private var hint: some View { Text(Self.hint).foregroundStyle(Color(\.overlay)).lineLimit(1) }

    /// One line where it fits, else two that break between keys, never at a smaller size.
    private var hintRows: some View {
        ViewThatFits(in: .horizontal) {
            hint.fixedSize()
            VStack(spacing: 2) {
                ForEach(Self.hintLines, id: \.self) { Text($0).foregroundStyle(Color(\.overlay)).lineLimit(1).fixedSize() }
            }
        }
    }
}

/// A whole status window, with its countdown.
struct CardView: View {
    let model: AppModel
    let text: String

    var body: some View {
        // Big windows step down in size until they fit.
        ViewThatFits(in: .vertical) {
            ForEach([18, 15, 12.5, 10.5, 8.5], id: \.self) { card(size: $0) }
        }
    }

    private func card(size: CGFloat) -> some View {
        let lines = text.split(separator: "\n").map(String.init)
        return VStack(alignment: .leading, spacing: size * 0.45) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                Text(line)
                    .font(.system(size: i == 0 ? size * 1.1 : size, weight: i == 0 ? .semibold : .regular, design: .rounded))
                    .foregroundStyle(Color(i == 0 ? \.teal : \.text))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                ProgressLine(fraction: model.cardFraction)
                Text(model.playing ? (model.holding ? "held" : "\(model.cardSeconds)s") : "paused")
                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(Color(\.subtext)).frame(width: 48, alignment: .trailing)
            }
            .padding(.top, size * 0.4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(size * 1.4)
        .background(Color(\.mantle), in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(\.teal).opacity(0.5)))
    }
}
