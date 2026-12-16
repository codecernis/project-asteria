import AppKit
import PlayerCore
import SwiftUI

struct CoverGrid: View {
    let model: AppModel
    static let cell: CGFloat = 150
    static let gap: CGFloat = 24
    /// Cover, title, progress and label. Fixed, so a click's cell is plain arithmetic.
    static let cellHeight: CGFloat = cell * 1.5 + 8 + 36 + 8 + 3 + 8 + 16

    /// The cell under a point in the grid, or nil between cells.
    static func index(at point: CGPoint, columns: Int, count: Int) -> Int? {
        let (column, row) = (Int(floor(point.x / (cell + gap))), Int(floor(point.y / (cellHeight + gap))))
        guard point.x >= 0, point.y >= 0, column < columns,
            point.x - CGFloat(column) * (cell + gap) < cell, point.y - CGFloat(row) * (cellHeight + gap) < cellHeight
        else { return nil }
        let i = row * columns + column
        return i < count ? i : nil
    }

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
                    // One view for every click: one per cell made each new row drop a frame.
                    .overlay { ClickArea(model: model, columns: count) }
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
            ZStack(alignment: .leading) {
                Capsule().fill(Color(\.overlay).opacity(0.35))
                Rectangle().fill(Color(\.red)).frame(width: CoverGrid.cell * fraction)
            }
            .frame(height: 3).clipShape(.capsule)
            Text(progressLabel(fraction))
                .font(.caption.monospacedDigit()).foregroundStyle(Color(fraction > 0 ? \.red : \.overlay)).frame(height: 16)
        }
        .frame(width: CoverGrid.cell, height: CoverGrid.cellHeight, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(book.title), \(progressLabel(fraction))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open(book) }
    }
}

struct CoverArt: View {
    let model: AppModel
    let book: BookInfo

    var body: some View {
        switch model.covers.slot(of: book.id).state {
        case .unknown: Color(\.mantle)
        case .none: GeneratedCover(title: book.title, id: book.id)
        case .ready(let image): Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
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
    let model: AppModel
    let columns: Int

    func makeNSView(context: Context) -> ClickView { ClickView(model: model) }
    func updateNSView(_ view: ClickView, context: Context) { view.columns = columns }

    final class ClickView: NSView {
        private let model: AppModel
        var columns = 1

        init(model: AppModel) {
            self.model = model
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }

        private func index(_ event: NSEvent) -> Int? {
            CoverGrid.index(at: convert(event.locationInWindow, from: nil), columns: columns, count: model.books.count)
        }

        override func mouseDown(with event: NSEvent) {
            if let i = index(event) { model.open(model.books[i]) }
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let i = index(event) else { return nil }
            model.selected = i
            return model.menu(for: model.books[i])
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
