import AppKit
import SwiftUI

/// The window's content, taking EPUB files dropped on the library.
final class DropView: NSHostingView<RootView> {
    var model: AppModel?

    convenience init(model: AppModel) {
        self.init(rootView: RootView(model: model))
        self.model = model
        registerForDraggedTypes([.fileURL])
    }

    private func files(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    /// Only the library takes files: a drop while reading would pull the eye off the page.
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation {
        guard let model, model.screen == .library, !files(info).isEmpty else { return [] }
        model.dropping = true
        return .copy
    }

    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        model?.dropping == true ? .copy : []
    }

    override func draggingExited(_ info: NSDraggingInfo?) { model?.dropping = false }
    override func draggingEnded(_ info: NSDraggingInfo) { model?.dropping = false }

    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        guard let model, model.screen == .library else { return false }
        model.dropping = false
        model.importer.add(files(info))
        return true
    }
}
