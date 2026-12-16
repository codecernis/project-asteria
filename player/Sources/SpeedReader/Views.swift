import PlayerCore
import SwiftUI

struct RootView: View {
    let model: AppModel

    var body: some View {
        ZStack {
            Color(\.base).ignoresSafeArea()
            switch model.screen {
            case .library: LibraryView(model: model)
            case .reader: ReaderView(model: model)
            }
            if let problem = model.problem {
                Text(problem)
                    .font(.callout).foregroundStyle(Color(\.mantle))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color(\.red), in: .capsule)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(24)
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: Library

struct LibraryView: View {
    let model: AppModel

    var body: some View {
        if model.books.isEmpty {
            VStack(spacing: 12) {
                Text("No books yet").font(.system(size: 28, weight: .medium, design: .serif)).foregroundStyle(Color(\.text))
                Text("Add one from the terminal:").foregroundStyle(Color(\.subtext))
                Text("kyle-cli book import <file.epub>")
                    .font(.system(.body, design: .monospaced)).foregroundStyle(Color(\.teal)).textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color(\.mantle), in: .rect(cornerRadius: 8))
            }
        } else {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Library").font(.system(size: 32, weight: .medium, design: .serif))
                            .foregroundStyle(Color(\.text)).padding(.bottom, 12)
                        ForEach(Array(model.books.enumerated()), id: \.element.id) { i, book in
                            BookRow(book: book, fraction: model.fraction(of: book), selected: i == model.selected)
                                .onTapGesture { model.open(book) }
                                .accessibilityAddTraits(.isButton)
                                .id(i)
                        }
                    }
                    .frame(maxWidth: 680).padding(.horizontal, 40).padding(.vertical, 36).frame(maxWidth: .infinity)
                }
                .scrollIndicators(.never)
                .onChange(of: model.selected) { _, i in scroll.scrollTo(i) }
            }
        }
    }
}

struct BookRow: View {
    let book: BookInfo
    let fraction: Double
    let selected: Bool

    private var label: String {
        if fraction <= 0 { return "New" }
        if fraction < 0.001 { return "Just started" }
        return fraction.formatted(.percent.precision(.fractionLength(fraction < 0.1 ? 1 : 0)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(book.title).font(.system(size: 18, weight: .medium, design: .serif)).foregroundStyle(Color(\.text))
                Spacer()
                Text(label)
                    .font(.callout.monospacedDigit()).foregroundStyle(Color(fraction > 0 ? \.red : \.overlay))
            }
            Text("\(book.author.isEmpty ? "Unknown author" : book.author) · \(book.chapters.count) chapters")
                .font(.callout).foregroundStyle(Color(\.subtext))
            ProgressLine(fraction: fraction)
        }
        .padding(16)
        .background(Color(selected ? \.surface : \.mantle), in: .rect(cornerRadius: 12))
        .contentShape(.rect)
    }
}

struct ProgressLine: View {
    let fraction: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(\.overlay).opacity(0.35))
                Rectangle().fill(Color(\.red)).frame(width: g.size.width * fraction)
            }
        }
        .frame(height: 3)
        .clipShape(.capsule)
    }
}

// MARK: Reader

struct ReaderView: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            reading
            if model.minimapVisible { strip }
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
                    Text(peek)
                        .font(.system(size: 15, design: .serif)).lineSpacing(5)
                        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .top)
                        .padding(.top, g.size.height * 0.42 + model.wordView.fontSize * 1.05 + 22)
                        .padding(.bottom, 64).padding(.horizontal, 40)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.playing)
        }
    }

    private static let hint = "space  play    h l  chapter    j k  word    ←  sentence    ↑↓  speed    m  map    esc  library"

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
                    if !model.playing { hint.minimumScaleFactor(0.8).frame(maxWidth: .infinity) }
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
    private var wpm: some View { Text("\(model.wpm) wpm").lineLimit(1).fixedSize() }
    private var hint: some View { Text(Self.hint).foregroundStyle(Color(\.overlay)).lineLimit(1) }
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
