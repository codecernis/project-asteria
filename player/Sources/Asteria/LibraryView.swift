import PlayerCore
import SwiftUI

struct LibraryView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Library").font(.system(size: 32, weight: .medium, design: .serif)).foregroundStyle(Color(\.text))
                Spacer()
                Button { model.chooseBooks() } label: {
                    Text("Import").font(.callout.weight(.medium)).foregroundStyle(Color(\.text))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Color(\.surface), in: .capsule)
                }
                .buttonStyle(PressStyle()).focusable(false)
                .opacity(model.access == .ready ? 1 : 0.5).disabled(model.access != .ready)
            }
            .padding(.bottom, 12)
            ImportRows(importer: model.importer)
            if model.access == .readOnly {
                FolderNotice(text: "This folder is read-only. You can read, but not import or delete.", model: model)
            }
            if model.access == .missing {
                missing
            } else if model.books.isEmpty {
                // Rows on their way in say enough.
                if model.importer.jobs.isEmpty { empty } else { Spacer() }
            } else {
                CoverGrid(model: model)
            }
        }
        .animation(Motion.settle, value: model.importer.jobs.map(\.id))
        .padding(.horizontal, 40).padding(.top, 36)
        // The window has no title of its own, so the name sits in the bar, level with the traffic lights.
        .overlay(alignment: .top) {
            Text("Asteria").font(Font(Theme.reading(13))).foregroundStyle(Color(\.subtext))
                .frame(height: 28).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        }
        .overlay {
            ZStack {
                if model.dropping {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color(\.teal), lineWidth: 2)
                        .padding(EdgeInsets(top: 34, leading: 10, bottom: 10, trailing: 10)).ignoresSafeArea().transition(.opacity)
                }
            }
            .animation(Motion.fade, value: model.dropping).allowsHitTesting(false)
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text(model.dropping ? "Drop to add" : "No books yet").font(.system(size: 28, weight: .medium, design: .serif)).foregroundStyle(Color(\.text))
            Text("Drop EPUB files here, or click Import.").foregroundStyle(Color(\.subtext))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 60)
    }

    private var missing: some View {
        VStack(spacing: 10) {
            Text("Can't find your library folder.")
                .font(.system(size: 24, weight: .medium, design: .serif)).foregroundStyle(Color(\.text))
            Text(model.library.booksFolder.path)
                .font(.system(.callout, design: .monospaced)).foregroundStyle(Color(\.subtext))
                .multilineTextAlignment(.center).textSelection(.enabled)
            FolderButton(model: model).padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 60)
    }
}

struct FolderButton: View {
    let model: AppModel

    var body: some View {
        Button { model.chooseLibraryFolder() } label: {
            Text("Choose folder…").font(.callout.weight(.medium)).foregroundStyle(Color(\.text))
                .padding(.horizontal, 14).padding(.vertical, 6).background(Color(\.surface), in: .capsule)
        }
        .buttonStyle(PressStyle()).focusable(false)
    }
}

struct FolderNotice: View {
    let text: String
    let model: AppModel

    var body: some View {
        HStack {
            Text(text).font(.callout).foregroundStyle(Color(\.text))
            Spacer(minLength: 12)
            FolderButton(model: model)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Color(\.mantle), in: .rect(cornerRadius: 10)).padding(.bottom, 12)
    }
}

/// One row per file being imported, between the header and the grid.
struct ImportRows: View {
    let importer: Importer

    /// More than this many scroll, so a big drop can't push the books off the screen.
    static let most = 4
    static let rowHeight: CGFloat = 40

    var body: some View {
        let asking = importer.jobs.filter { $0.state == .asking }.count
        VStack(spacing: 6) {
            if asking > 1 {
                HStack {
                    Spacer()
                    RowButton(title: "Replace All") { importer.replaceAll() }
                }
            }
            if importer.jobs.count > Self.most {
                ScrollView { VStack(spacing: 6) { rows } }.frame(height: (Self.rowHeight + 6) * CGFloat(Self.most))
            } else {
                rows
            }
        }
        .padding(.bottom, importer.jobs.isEmpty ? 0 : 12)
    }

    /// What needs an answer or went wrong comes first, then what's running.
    private var rows: some View {
        ForEach(importer.jobs.filter(\.needsYou) + importer.jobs.filter { !$0.needsYou }) { job in
            HStack(spacing: 12) {
                Text(job.title ?? job.file.deletingPathExtension().lastPathComponent).font(.callout.weight(.medium)).foregroundStyle(Color(\.text))
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                status(job)
            }
            .padding(.horizontal, 14).frame(height: Self.rowHeight)
            .background(Color(\.mantle), in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(\.surface)))
            .transition(Motion.pass(from: -8))
        }
    }

    @ViewBuilder private func status(_ job: Importer.Job) -> some View {
        switch job.state {
        case .waiting: Text("Waiting").font(.callout).foregroundStyle(Color(\.faint))
        case .working(let done): Bar(fraction: done).frame(width: 160)
        case .asking:
            Text("Already in your library.").font(.callout).foregroundStyle(Color(\.subtext))
            RowButton(title: "Replace") { importer.replace(job.id) }
            RowButton(title: "Cancel") { importer.cancel(job.id) }
        case .done: Text("Added").font(.callout).foregroundStyle(Color(\.teal))
        case .failed(let reason):
            Text(reason).font(.callout).foregroundStyle(Color(\.error)).lineLimit(1).truncationMode(.tail).help(reason)
            Button { importer.dismiss(job.id) } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Color(\.subtext)).frame(width: 20, height: 20)
                    .contentShape(.rect)
            }
            .buttonStyle(PressStyle()).focusable(false).accessibilityLabel("Close")
        }
    }
}

struct RowButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.callout.weight(.medium)).foregroundStyle(Color(\.text))
                .padding(.horizontal, 10).padding(.vertical, 3).background(Color(\.surface), in: .capsule)
        }
        .buttonStyle(PressStyle()).focusable(false)
    }
}

struct Bar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(\.overlay).opacity(0.35))
                Rectangle().fill(Color(\.teal)).frame(width: g.size.width * fraction).animation(.linear(duration: 0.2), value: fraction)
            }
        }
        .frame(height: 4).clipShape(.capsule)
    }
}
