import AppKit
import PlayerCore
import SwiftUI

struct CoverGrid: View {
    let model: AppModel
    static let cell: CGFloat = 150
    static let rowGap: CGFloat = 32
    /// Room for the ring around a cover at the edge.
    static let rim: CGFloat = 6
    /// Cover, title, progress. Fixed, so a click's cell is plain arithmetic.
    static let cellHeight: CGFloat = cell * 1.5 + 8 + 36 + 8 + 16

    /// How the covers share a width: as many as fit 24 pt apart, then spread to both margins.
    struct Columns: Equatable {
        let count: Int
        let gap: CGFloat

        init(width: CGFloat) {
            count = max(1, Int((width + 24) / (cell + 24)))
            gap = count > 1 ? (width - CGFloat(count) * cell) / CGFloat(count - 1) : 24
        }

        /// A cover, in the grid's own coordinates.
        func cover(_ i: Int) -> CGRect {
            CGRect(x: CGFloat(i % count) * (cell + gap), y: CGFloat(i / count) * (cellHeight + rowGap), width: cell, height: cell * 1.5)
        }

        /// The cell under a point, or nil between cells.
        func index(at point: CGPoint, of total: Int) -> Int? {
            guard point.x >= 0, point.y >= 0 else { return nil }
            let (column, row) = (Int(point.x / (cell + gap)), Int(point.y / (cellHeight + rowGap)))
            guard column < count, point.x - CGFloat(column) * (cell + gap) < cell, point.y - CGFloat(row) * (cellHeight + rowGap) < cellHeight
            else { return nil }
            let i = row * count + column
            return i < total ? i : nil
        }
    }

    var body: some View {
        GeometryReader { g in
            let columns = Columns(width: g.size.width)
            ScrollViewReader { scroll in
                ScrollView {
                    // Every row at once, not as each comes into view: that work landed in the middle of a scroll.
                    // It costs about 1 ms a book when the library opens.
                    VStack(alignment: .leading, spacing: Self.rowGap) {
                        ForEach(Array(stride(from: 0, to: model.books.count, by: columns.count)), id: \.self) { first in
                            HStack(spacing: columns.gap) {
                                ForEach(model.books[first..<min(first + columns.count, model.books.count)]) { book in
                                    CoverCell(model: model, book: book).id(book.id)
                                }
                            }
                        }
                    }
                    // One view each for the lifted cover, the ring and every click: one per cell made each new row
                    // drop a frame, and each arrow key redraw every cover.
                    .overlay(alignment: .topLeading) { LiftedCover(model: model, columns: columns) }
                    .overlay(alignment: .topLeading) { Ring(model: model, columns: columns) }
                    .overlay { ClickArea(model: model, columns: columns) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Self.rim).padding(.vertical, 12).padding(.bottom, 24)
                }
                .scrollIndicators(.never)
                .padding(.horizontal, -Self.rim)
                .onChange(of: model.selected) { _, i in
                    if model.books.indices.contains(i) { scroll.scrollTo(model.books[i].id) }
                }
            }
            .onChange(of: columns.count, initial: true) { _, n in model.columns = n }
        }
    }
}

/// Around the picked cover, sliding from one to the next.
private struct Ring: View {
    let model: AppModel
    let columns: CoverGrid.Columns

    var body: some View {
        if model.books.indices.contains(model.selected) {
            let cover = columns.cover(model.selected)
            RoundedRectangle(cornerRadius: 9).strokeBorder(Color(\.text), lineWidth: 2)
                .frame(width: cover.width + 8, height: cover.height + 8)
                .offset(x: cover.minX - 4, y: cover.minY - 4)
                .animation(model.ringGlides && !Motion.reduced ? Motion.snap : nil, value: model.selected)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// The cover under the pointer, a little nearer.
private struct LiftedCover: View {
    let model: AppModel
    let columns: CoverGrid.Columns

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let i = model.hovered, model.books.indices.contains(i) {
                let cover = columns.cover(i)
                CoverArt(model: model, book: model.books[i])
                    .frame(width: cover.width, height: cover.height).clipShape(.rect(cornerRadius: 6))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
                    .transition(Motion.reduced ? .opacity : .opacity.combined(with: .scale(scale: 1 / 1.03)))
                    .scaleEffect(Motion.reduced ? 1 : 1.03)
                    .offset(x: cover.minX, y: cover.minY)
                    .id(model.books[i].id)
            }
        }
        .animation(Motion.snap, value: model.hovered)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// A cover by itself: the picture, or the title on a colour.
struct CoverArt: View {
    let model: AppModel
    let book: BookInfo

    var body: some View {
        switch model.covers.slot(of: book.id).state {
        case .ready(let image): Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        case .none: GeneratedCover(title: book.title, id: book.id)
        case .unknown: Color(\.mantle)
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

    private static let cover = CGRect(x: 0, y: 0, width: CoverGrid.cell, height: CoverGrid.cell * 1.5)

    var body: some View {
        let fraction = model.fraction(of: book)
        let label = progressLabel(fraction)
        let state = model.covers.slot(of: book.id).state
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
            // A hairline, so a dark cover still has an edge.
            context.stroke(
                Path(roundedRect: Self.cover.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 5.5), with: .color(Color(\.text).opacity(0.12)), lineWidth: 1)
            let title = Text(book.title).font(.system(size: 14, design: .serif)).foregroundStyle(Color(\.text))
            context.draw(title, in: CGRect(x: 0, y: Self.cover.maxY + 8, width: CoverGrid.cell, height: 36))
            let y = Self.cover.maxY + 60
            guard fraction > 0 else {
                return context.draw(Text(label).font(.caption).foregroundStyle(Color(\.faint)), at: CGPoint(x: 0, y: y), anchor: .leading)
            }
            let progress = context.resolve(Text(label).font(.caption.monospacedDigit()).foregroundStyle(Color(\.subtext)))
            let width = progress.measure(in: Self.cover.size).width
            context.draw(progress, at: CGPoint(x: CoverGrid.cell, y: y), anchor: .trailing)
            let bar = CGRect(x: 0, y: y - 1.5, width: CoverGrid.cell - width - 10, height: 3)
            context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(Color(\.overlay).opacity(0.35)))
            var done = bar
            done.size.width *= fraction
            context.drawLayer { layer in
                layer.clip(to: Path(roundedRect: bar, cornerRadius: 1.5))
                layer.fill(Path(done), with: .color(Color(\.red)))
            }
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
    private static let colours: [KeyPath<Theme.Type, NSColor>] = [\.teal, \.lavender, \.title, \.error]

    var body: some View {
        ZStack {
            Color(Self.colours[Int(stableHash(id) % UInt64(Self.colours.count))])
            Text(title).font(.system(size: 22, weight: .semibold, design: .serif)).foregroundStyle(Color(\.base))
                .multilineTextAlignment(.center).minimumScaleFactor(0.5).padding(18)
        }
    }
}

/// Takes the click that opens a book and the right-click that shows its menu, and says which cover the pointer is on.
struct ClickArea: NSViewRepresentable {
    let model: AppModel
    let columns: CoverGrid.Columns

    func makeNSView(context: Context) -> ClickView { ClickView(model: model, columns: columns) }
    func updateNSView(_ view: ClickView, context: Context) { view.columns = columns }

    final class ClickView: NSView {
        private let model: AppModel
        var columns: CoverGrid.Columns

        init(model: AppModel, columns: CoverGrid.Columns) {
            self.model = model
            self.columns = columns
            super.init(frame: .zero)
            model.grid = self
            addTrackingArea(NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        }

        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }

        private func index(_ event: NSEvent) -> Int? {
            columns.index(at: convert(event.locationInWindow, from: nil), of: model.books.count)
        }

        /// A cover in window coordinates, if all of it is in view.
        func cover(_ i: Int) -> CGRect? {
            let rect = columns.cover(i)
            return visibleRect.insetBy(dx: -8, dy: -8).contains(rect) ? convert(rect, to: nil) : nil
        }

        override func mouseDown(with event: NSEvent) {
            if let i = index(event) { model.openFromGrid(i) }
        }

        override func mouseMoved(with event: NSEvent) { hover(index(event)) }
        override func mouseExited(with event: NSEvent) { hover(nil) }
        /// Covers move under a still pointer while scrolling; nothing should jump up at it.
        override func scrollWheel(with event: NSEvent) {
            hover(nil)
            super.scrollWheel(with: event)
        }
        private func hover(_ i: Int?) { if model.hovered != i { model.hovered = i } }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let i = index(event) else { return nil }
            model.ringGlides = true
            model.selected = i
            return model.menu(for: model.books[i])
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

// MARK: Opening and closing with the cover

extension AppModel {
    private func art(of book: BookInfo) -> NSImage? {
        switch covers.slot(of: book.id).state {
        case .ready(let image): return image
        case .unknown: return nil
        case .none:
            let drawn = ImageRenderer(content: GeneratedCover(title: book.title, id: book.id).frame(width: CoverStore.size.width, height: CoverStore.size.height))
            drawn.scale = 2
            return drawn.nsImage
        }
    }

    func openFromGrid(_ i: Int) {
        guard books.indices.contains(i) else { return }
        let book = books[i]
        let view = mainWindow?.contentView
        let from = view.flatMap { view in grid?.cover(i).map { view.convert($0, from: nil) } }
        let image = art(of: book)
        hovered = nil
        open(book)
        if let view, screen == .reader { flight.open(image, from: from, in: view) }
    }

    /// Esc: the book closes into its cover, which is first now, as the one read last.
    func closeToGrid() {
        let image = reader.flatMap { art(of: $0.book) }
        close()
        guard let view = mainWindow?.contentView else { return }
        flight.close(image, in: view) { [weak self] in
            self?.grid.flatMap { grid in grid.window == nil ? nil : grid.cover(0) }.map { view.convert($0, from: nil) }
        }
    }
}
