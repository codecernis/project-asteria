/// The pages of Settings.
enum SettingsTab: String, CaseIterable {
    case reading = "Reading", appearance = "Appearance", library = "Library"
    var symbol: String {
        switch self {
        case .reading: "book"
        case .appearance: "textformat"
        case .library: "books.vertical"
        }
    }
}
