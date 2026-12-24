import CGtk

/// On a Russian or Greek keyboard, say, what the key would type on the person's Latin one; otherwise what it types.
private func latin(_ value: UInt32, _ code: UInt32) -> UInt32 {
    guard gdk_keyval_to_unicode(value) > 0x24F else { return value }
    var (values, count): (UnsafeMutablePointer<guint>?, gint) = (nil, 0)
    guard gdk_display_map_keycode(gdk_display_get_default(), code, nil, &values, &count) != 0, let values else { return value }
    defer { g_free(values) }
    return (0..<Int(count)).map { values[$0] }.first { (0x21...0x7E).contains($0) } ?? value
}

extension Key {
    init?(_ value: UInt32) {
        switch gdk_keyval_to_lower(value) {
        case 0x20: self = .space
        case 0xFF51, 0xFF96: self = .left
        case 0xFF52, 0xFF97: self = .up
        case 0xFF53, 0xFF98: self = .right
        case 0xFF54, 0xFF99: self = .down
        case 0xFF1B: self = .escape
        case 0xFF0D, 0xFF8D: self = .enter
        case 0x68: self = .previousChapter
        case 0x6C: self = .nextChapter
        case 0x6A: self = .wordBack
        case 0x6B: self = .wordForward
        case 0x5B: self = .rewind
        case 0x5D: self = .skip
        case 0x74: self = .chapters
        case 0x6D: self = .minimap
        case 0x62: self = .back
        default: return nil
        }
    }
}

/// Sends the main window's keys to the model.
final class Keys {
    private let model: AppModel
    /// Keys that went down and haven't come up, by key code. An up is matched by code whatever its modifiers, so none can stay "down".
    private var held: [UInt32: Key] = [:]
    /// Ctrl with a key; true if it's one of the app's.
    var shortcut: (UInt32) -> Bool = { _ in false }

    init(model: AppModel) { self.model = model }

    /// Focus left: no up will arrive for these.
    func forget() { held = [:] }

    func down(_ value: UInt32, _ code: UInt32, _ state: GdkModifierType) -> Bool {
        // A menu keeps its own keys.
        if model.screens.window?.menuIsUp == true { return false }
        let ctrl = state.rawValue & GDK_CONTROL_MASK.rawValue != 0
        let other = state.rawValue & (GDK_ALT_MASK.rawValue | GDK_SUPER_MASK.rawValue | GDK_META_MASK.rawValue) != 0
        // GTK sends a held key again without saying so.
        if let key = held[code] { return ctrl || other ? true : model.keyDown(key, isRepeat: true) }
        if ctrl, !other { return shortcut(gdk_keyval_to_lower(latin(value, code))) }
        guard !other else { return false }
        if value == 0xFFFF, model.screen == .library, model.access == .ready, let book = model.targetBook {
            model.confirmDelete(book)
            return true
        }
        // In the chapter search a letter is a letter.
        guard let key = Key(model.chapterListVisible ? value : latin(value, code)), model.keyDown(key, isRepeat: false) else { return false }
        held[code] = key
        return true
    }

    func up(_ code: UInt32) { if let key = held.removeValue(forKey: code) { model.keyUp(key) } }
}
