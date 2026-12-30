/// The keys the book window answers to, whatever they're called on a keyboard.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Key {
    Space,
    Left,
    Right,
    Up,
    Down,
    PreviousChapter,
    NextChapter,
    WordBack,
    WordForward,
    Rewind,
    Skip,
    Chapters,
    Minimap,
    Back,
    Escape,
    Enter,
}
