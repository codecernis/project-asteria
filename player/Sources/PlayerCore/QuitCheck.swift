/// What to tell Kyle before the app quits with books he added by hand still importing.
public enum QuitCheck {
    /// nil when quitting loses nothing; otherwise the alert's message.
    public static func warning(handAdded unfinished: Int) -> String? {
        switch unfinished {
        case ..<1: nil
        case 1: "A book is still importing. Quit anyway, and it won't be added."
        default: "\(unfinished) books are still importing. Quit anyway, and they won't be added."
        }
    }
}
