use asteria_core::quit_check::warning;

#[test]
fn nothing_waiting_means_no_warning() {
    assert_eq!(warning(0), None);
}

#[test]
fn one_book() {
    assert_eq!(warning(1).unwrap(), "A book is still importing. Quit anyway, and it won't be added.");
}

#[test]
fn several_books() {
    assert_eq!(warning(3).unwrap(), "3 books are still importing. Quit anyway, and they won't be added.");
}
