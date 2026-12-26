import Foundation

/// Interface language. English unless the user chooses otherwise.
enum Language: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case russian = "ru"

    static let storageKey = "language"

    /// Lets tests check a language without changing the settings.
    @TaskLocal static var override: Language?

    /// The choice is kept in UserDefaults, so it survives restarts.
    static var current: Language {
        override ?? UserDefaults.standard.string(forKey: storageKey).flatMap(Language.init) ?? .english
    }

    var id: String { rawValue }

    /// Each language is named in itself, so that it can be found whatever the current one is.
    var name: String {
        switch self {
        case .english: "English"
        case .russian: "Русский"
        }
    }

    /// For numbers: “51.4 GB” or “51,4 ГБ”.
    var locale: Locale {
        switch self {
        case .english: Locale(identifier: "en_GB")
        case .russian: Locale(identifier: "ru_RU")
        }
    }

    /// Menus and the file dialog are drawn by macOS, which reads the language from here at launch.
    func applyToSystemMenus() {
        UserDefaults.standard.set([rawValue], forKey: "AppleLanguages")
    }
}

/// Text in the current language. Both versions sit side by side, so the compiler does not let us forget one.
func tr(_ english: String, _ russian: String) -> String {
    Language.current == .russian ? russian : english
}
