import PlayerCore
import SwiftUI

/// The chapter list (`t`): a search field over the chapters it finds.
struct ChapterList: View {
    let model: AppModel
    @FocusState private var focused: Bool

    static let width: CGFloat = 440
    static let headerHeight: CGFloat = 48
    static let rowHeight: CGFloat = 30

    private var titles: [BookInfo.ChapterInfo] { model.reader?.book.chapters ?? [] }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .top) {
                // Dims the page, and a click outside closes the list.
                Color.black.opacity(0.35).contentShape(.rect).onTapGesture { model.closeChapterList() }
                VStack(spacing: 0) {
                    field
                    Rectangle().fill(Color(\.surface)).frame(height: 1)
                    rows
                }
                .frame(width: Self.width, height: height(in: g.size))
                .background(Color(\.mantle), in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(\.surface)))
                .clipShape(.rect(cornerRadius: 14))
                .panelShadow()
                .padding(.top, (g.size.height * 0.15).rounded())
            }
        }
    }

    /// As tall as its rows, up to 70% of the window. The top stays put as you type.
    private func height(in size: CGSize) -> CGFloat {
        let rows = CGFloat(max(model.chapterMatches.count, 2)) * Self.rowHeight + 12
        return min((size.height * 0.7).rounded(), Self.headerHeight + 1 + rows)
    }

    private var field: some View {
        TextField("Search chapters", text: Binding(get: { model.chapterQuery }, set: { model.searchChapters($0) }))
            .textFieldStyle(.plain).font(.system(size: 15)).foregroundStyle(Color(\.text))
            .focused($focused)
            .padding(.horizontal, 18).frame(height: Self.headerHeight)
            .onAppear { focused = true }
    }

    @ViewBuilder private var rows: some View {
        if model.chapterMatches.isEmpty {
            Text("No chapters match.").font(.callout).foregroundStyle(Color(\.subtext))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(model.chapterMatches.enumerated()), id: \.element) { row, chapter in
                            self.row(row, chapter)
                        }
                    }
                    .padding(.vertical, 6)
                }
                // At the top of the list the first row sits right below the field.
                .onAppear { scroll(proxy, anchor: .center) }
                .onChange(of: model.chapterSelected) { scroll(proxy, anchor: nil) }
                .onChange(of: model.chapterMatches) { scroll(proxy, anchor: .top) }
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, anchor: UnitPoint?) {
        guard model.chapterMatches.indices.contains(model.chapterSelected) else { return }
        proxy.scrollTo(model.chapterMatches[model.chapterSelected], anchor: anchor)
    }

    private func row(_ row: Int, _ chapter: Int) -> some View {
        let current = chapter == model.reader?.chapterIndex
        return HStack(spacing: 12) {
            Text(titles.indices.contains(chapter) ? titles[chapter].title : "").lineLimit(1)
                .foregroundStyle(Color(\.text))
            Spacer(minLength: 0)
            Text(verbatim: String(chapter + 1)).font(.callout.monospacedDigit())
                .foregroundStyle(Color(row == model.chapterSelected ? \.subtext : \.faint))
        }
        .font(.system(size: 14, weight: current ? .semibold : .regular))
        .padding(.horizontal, 14).frame(height: Self.rowHeight)
        .background(row == model.chapterSelected ? Color(\.surface) : .clear, in: .rect(cornerRadius: 6))
        .overlay(alignment: .leading) {
            if current { Capsule().fill(Color(\.red)).frame(width: 3, height: 16).padding(.leading, 4) }
        }
        .padding(.horizontal, 6)
        .contentShape(.rect)
        .onTapGesture { model.chooseChapter(at: row) }
    }
}
