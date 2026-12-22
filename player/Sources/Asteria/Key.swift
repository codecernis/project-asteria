import AppKit

enum Key {
    case space, left, right, up, down, previousChapter, nextChapter, wordBack, wordForward
    case rewind, skip, chapters, minimap, back, escape, enter

    init?(_ event: NSEvent) {
        // A key-up counts whatever is held, so ⌘ pressed mid-hold can't leave its key down.
        guard event.type == .keyUp || event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return nil }
        switch (event.keyCode, event.charactersIgnoringModifiers?.lowercased()) {
        case (49, _): self = .space
        case (123, _): self = .left
        case (124, _): self = .right
        case (126, _): self = .up
        case (125, _): self = .down
        case (53, _): self = .escape
        case (36, _), (76, _): self = .enter
        case (_, "h"): self = .previousChapter
        case (_, "l"): self = .nextChapter
        case (_, "j"): self = .wordBack
        case (_, "k"): self = .wordForward
        case (_, "["): self = .rewind
        case (_, "]"): self = .skip
        case (_, "t"): self = .chapters
        case (_, "m"): self = .minimap
        case (_, "b"): self = .back
        default: return nil
        }
    }
}
