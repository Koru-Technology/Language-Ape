import Foundation

/// Language Ape is for learning Dutch. The few facts about the study language that the app needs
/// live here.
nonisolated enum Dutch {
    static let code = "nl"
    static let language = Locale.Language(identifier: "nl")

    /// "Dutch", in the user's own language.
    static var displayName: String {
        Locale.current.localizedString(forLanguageCode: code)?.capitalized(with: .current) ?? "Dutch"
    }

    /// The language translations are shown in: the device language, or English when the device
    /// itself is set to Dutch.
    static var translationTarget: Locale.Language {
        let current = Locale.current.language
        if let code = current.languageCode?.identifier, code != Self.code {
            return current
        }
        return Locale.Language(identifier: "en")
    }
}
