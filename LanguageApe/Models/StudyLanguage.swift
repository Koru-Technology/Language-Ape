import Foundation

/// Languages a user can study in v1.
nonisolated enum StudyLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case spanish = "es"
    case dutch = "nl"
    case japanese = "ja"

    var id: String { rawValue }
    var code: String { rawValue }

    var localeLanguage: Locale.Language { Locale.Language(identifier: rawValue) }

    /// Name in the user's own language, e.g. "Spanish".
    var displayName: String {
        Locale.current.localizedString(forLanguageCode: rawValue)?.capitalized(with: .current) ?? rawValue
    }

    /// Name in the language itself, e.g. "Español".
    var nativeName: String {
        Locale(identifier: rawValue).localizedString(forLanguageCode: rawValue)?
            .capitalized(with: Locale(identifier: rawValue)) ?? rawValue
    }

    var flag: String {
        switch self {
        case .spanish: "🇪🇸"
        case .dutch: "🇳🇱"
        case .japanese: "🇯🇵"
        }
    }

    /// Whether words in running text are separated by spaces.
    var usesSpaces: Bool { self != .japanese }

    /// The language translations are shown in: the device language, or English
    /// if the device language is itself one of the study languages.
    static var nativeLanguage: Locale.Language {
        let current = Locale.current.language
        if let code = current.languageCode?.identifier,
           StudyLanguage(rawValue: code) == nil {
            return current
        }
        return Locale.Language(identifier: "en")
    }
}
