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
                    // Every row at once, not as each comes into view: that work landed in the middle of a scroll.
                    // It costs about 1 ms a book when the library opens.
                    VStack(alignment: .leading, spacing: Self.gap) {
                        ForEach(Array(stride(from: 0, to: model.books.count, by: count)), id: \.self) { first in
                            HStack(spacing: Self.gap) {
                                ForEach(Array(model.books.enumerated())[first..<min(first + count, model.books.count)], id: \.element.id) { i, book in
                                    CoverCell(model: model, book: book, index: i).id(book.id)
                                }
                            }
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

/// One drawing for the whole cell. As a dozen small views, a row took longer to appear than a frame lasts.
struct CoverCell: View {
    let model: AppModel
    let book: BookInfo
    let index: Int

    private static let cover = CGRect(x: 0, y: 0, width: CoverGrid.cell, height: CoverGrid.cell * 1.5)

    var body: some View {
        let fraction = model.fraction(of: book)
        let label = progressLabel(fraction)
        let state = model.covers.slot(of: book.id).state
        let picked = index == model.selected
        Canvas { context, _ in
            let shape = Path(roundedRect: Self.cover, cornerRadius: 6)
            switch state {
            case .ready(let image):
                // Fills the space, cut off evenly at the sides or at the top and bottom.
                let scale = max(Self.cover.width / image.size.width, Self.cover.height / image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                context.drawLayer { layer in
                    layer.clip(to: shape)
                    layer.draw(
                        Image(nsImage: image),
                        in: CGRect(x: Self.cover.midX - size.width / 2, y: Self.cover.midY - size.height / 2, width: size.width, height: size.height))
                }
            case .unknown: context.fill(shape, with: .color(Color(\.mantle)))
            case .none: break  // GeneratedCover, behind
            }
            if picked {
                context.stroke(Path(roundedRect: Self.cover.insetBy(dx: 1, dy: 1), cornerRadius: 5), with: .color(Color(\.red)), lineWidth: 2)
            }
            let title = Text(book.title).font(.system(size: 14, design: .serif)).foregroundStyle(Color(\.text))
            context.draw(title, in: CGRect(x: 0, y: Self.cover.maxY + 8, width: CoverGrid.cell, height: 36))
            let bar = CGRect(x: 0, y: Self.cover.maxY + 52, width: CoverGrid.cell, height: 3)
            context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(Color(\.overlay).opacity(0.35)))
            if fraction > 0 {
                var done = bar
                done.size.width *= fraction
                context.drawLayer { layer in
                    layer.clip(to: Path(roundedRect: bar, cornerRadius: 1.5))
                    layer.fill(Path(done), with: .color(Color(\.red)))
                }
            }
            let progress = Text(label).font(.caption.monospacedDigit()).foregroundStyle(Color(fraction > 0 ? \.red : \.overlay))
            context.draw(progress, at: CGPoint(x: 0, y: bar.maxY + 16), anchor: .leading)
        }
        .background(alignment: .top) {
            if case .none = state {
                GeneratedCover(title: book.title, id: book.id)
                    .frame(width: CoverGrid.cell, height: CoverGrid.cell * 1.5).clipShape(.rect(cornerRadius: 6))
            }
        }
        .frame(width: CoverGrid.cell, height: CoverGrid.cellHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(book.title), \(label)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open(book) }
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
