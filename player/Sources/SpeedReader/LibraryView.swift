import PlayerCore
import SwiftUI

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
