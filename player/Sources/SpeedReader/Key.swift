import AppKit

enum Key {
    case space, left, right, up, down, previousChapter, nextChapter, wordBack, wordForward, minimap, escape, enter

    init?(_ event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return nil }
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
        case (_, "m"): self = .minimap
        default: return nil
        }
    }
}
