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
