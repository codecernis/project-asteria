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
            ZStack {
                if let problem = model.problem { pill(problem).transition(Motion.pass(from: 8)) }
            }
            .animation(Motion.settle, value: model.problem)
        }
        // The colours aren't observed, so a new theme or typeface is a new page.
        .id("\(model.settings.theme.rawValue) \(model.settings.font.rawValue)")
        .preferredColorScheme(Theme.scheme)
    }

    /// Something went wrong. A click puts it away.
    private func pill(_ problem: String) -> some View {
        Button { model.problem = nil } label: {
            HStack(spacing: 10) {
                Text(problem).font(.callout).multilineTextAlignment(.leading)
                Image(systemName: "xmark").font(.caption.weight(.bold))
            }
            .foregroundStyle(Color(\.mantle))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color(\.error), in: .rect(cornerRadius: 16))
        }
        .buttonStyle(PressStyle()).focusable(false)
        .accessibilityLabel(problem).accessibilityHint("Closes this message")
        .frame(maxHeight: .infinity, alignment: .bottom).padding(24)
    }
}

struct ProgressLine: View {
    let fraction: Double
    var height: CGFloat = 3
    var color: KeyPath<Theme.Type, NSColor> = \.red

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(\.overlay).opacity(0.35))
                Rectangle().fill(Color(color)).frame(width: g.size.width * fraction)
            }
        }
        .frame(height: height)
        .clipShape(.capsule)
    }
}
