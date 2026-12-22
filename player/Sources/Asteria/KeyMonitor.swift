import AppKit

/// Sends the main window's key events to the model.
final class KeyMonitor {
    private let model: AppModel
    private let window: NSWindow
    /// Keys that went down and haven't come up, by key code. An up is matched
    /// by code whatever its modifiers or characters, so none can stay "down".
    private var held: [UInt16: Key] = [:]
    private var monitor: Any?

    init(model: AppModel, window: NSWindow) {
        self.model = model
        self.window = window
    }

    func install() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [self] event in handle(event) }
    }

    /// Focus left: no up will arrive for these.
    func forget() { held = [:] }

    /// A self-test counts what the app took: called with each event and whether it was used up.
    nonisolated(unsafe) static var observer: ((NSEvent, Bool) -> Void)?

    private func handle(_ event: NSEvent) -> NSEvent? {
        let result = route(event)
        Self.observer?(event, result == nil)
        return result
    }

    private func route(_ event: NSEvent) -> NSEvent? {
        // The Mac drops key-ups while ⌘ is down, so ⌘ ends every hold.
        if event.type == .flagsChanged {
            if event.modifierFlags.contains(.command) { releaseAll() }
            return event
        }
        // Settings, panels and sheets keep their own keys.
        guard event.window === window else { return event }
        if event.type == .keyUp {
            if let key = held.removeValue(forKey: event.keyCode) { model.keyUp(key) }
            return event
        }
        // Nothing covers the word once there's a key to answer.
        if !event.isARepeat { model.flight.cancel() }
        guard let key = Key(event) else { return event }
        // Letters typed into a field are the field's, except in the chapter list, which sorts out its own.
        if !model.chapterListVisible, (window.firstResponder as? NSText)?.isFieldEditor == true { return event }
        guard model.keyDown(key, isRepeat: event.isARepeat) else { return event }
        held[event.keyCode] = key
        return nil
    }

    private func releaseAll() {
        let keys = held.values
        held = [:]
        for key in keys { model.keyUp(key) }
    }
}
