import AppKit
import PlayerCore
import SwiftUI

struct CoverGrid: View {
    let model: AppModel
    static let cell: CGFloat = 150
    static let gap: CGFloat = 24

    var body: some View {
        GeometryReader { g in
            let count = max(1, Int((g.size.width + Self.gap) / (Self.cell + Self.gap)))
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(Self.cell), spacing: Self.gap), count: count),
                        alignment: .leading, spacing: Self.gap
                    ) {
                        ForEach(Array(model.books.enumerated()), id: \.element.id) { i, book in
                            CoverCell(model: model, book: book, index: i).id(book.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12).padding(.bottom, 24)
                }
                .scrollIndicators(.never)
                .onChange(of: model.selected) { _, i in
                    if model.books.indices.contains(i) { scroll.scrollTo(model.books[i].id) }
                }
            }
            .onChange(of: count, initial: true) { _, n in model.columns = n }
        }
    }
}

/// "New", "Just started" or a percentage.
func progressLabel(_ fraction: Double) -> String {
    if fraction <= 0 { return "New" }
    if fraction < 0.001 { return "Just started" }
    return fraction.formatted(.percent.precision(.fractionLength(fraction < 0.1 ? 1 : 0)))
}

struct CoverCell: View {
    let model: AppModel
    let book: BookInfo
    let index: Int

    var body: some View {
        let fraction = model.fraction(of: book)
        VStack(alignment: .leading, spacing: 8) {
            CoverArt(model: model, book: book)
                .frame(width: CoverGrid.cell, height: CoverGrid.cell * 1.5)
                .clipShape(.rect(cornerRadius: 6))
                .overlay {
                    if index == model.selected { RoundedRectangle(cornerRadius: 6).strokeBorder(Color(\.red), lineWidth: 2) }
                }
            Text(book.title).font(.system(size: 14, design: .serif)).foregroundStyle(Color(\.text))
                // A fixed two-line height: reservesSpace came out a little shorter than two real lines.
                .lineLimit(2).frame(width: CoverGrid.cell, height: 36, alignment: .topLeading)
            ProgressLine(fraction: fraction)
            Text(progressLabel(fraction))
                .font(.caption.monospacedDigit()).foregroundStyle(Color(fraction > 0 ? \.red : \.overlay))
        }
        .frame(width: CoverGrid.cell)
        .overlay {
            ClickArea(
                open: { model.open(book) },
                menu: {
                    model.selected = index
                    return model.menu(for: book)
                })
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open(book) }
    }
}

struct CoverArt: View {
    let model: AppModel
    let book: BookInfo

    var body: some View {
        if let file = model.library.cover(of: book.id) {
            if let image = model.covers.image(at: file) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color(\.mantle)
            }
        } else {
            GeneratedCover(title: book.title, id: book.id)
        }
    }
}

/// The title on a theme colour, the same colour every time for a book.
struct GeneratedCover: View {
    let title: String
    let id: String
    private static let colours: [KeyPath<Theme.Type, NSColor>] = [\.teal, \.lavender, \.mauve, \.red]

    var body: some View {
        ZStack {
            Color(Self.colours[Int(stableHash(id) % UInt64(Self.colours.count))])
            Text(title).font(.system(size: 22, weight: .semibold, design: .serif)).foregroundStyle(Color(\.base))
                .multilineTextAlignment(.center).minimumScaleFactor(0.5).padding(18)
        }
    }
}

/// Takes the click that opens a book and the right-click that shows its menu.
struct ClickArea: NSViewRepresentable {
    let open: () -> Void
    let menu: () -> NSMenu

    func makeNSView(context: Context) -> ClickView { ClickView() }

    func updateNSView(_ view: ClickView, context: Context) {
        view.open = open
        view.menuMaker = menu
    }

    final class ClickView: NSView {
        var open: () -> Void = {}
        var menuMaker: () -> NSMenu = { NSMenu() }

        override func mouseDown(with event: NSEvent) { open() }
        override func menu(for event: NSEvent) -> NSMenu? { menuMaker() }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
