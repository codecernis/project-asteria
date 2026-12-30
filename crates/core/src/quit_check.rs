//! What to say before the app quits with books added by hand still importing.

/// `None` when quitting loses nothing; otherwise the alert's message.
pub fn warning(hand_added: usize) -> Option<String> {
    match hand_added {
        0 => None,
        1 => Some("A book is still importing. Quit anyway, and it won't be added.".into()),
        n => Some(format!("{n} books are still importing. Quit anyway, and they won't be added.")),
    }
}
