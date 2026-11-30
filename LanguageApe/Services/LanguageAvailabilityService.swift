import Foundation
import Observation
import Translation

/// Whether a study language can be translated on this device.
enum PackStatus: Equatable {
    case unknown
    case installed
    case downloadable
    case unsupported

    init(_ status: LanguageAvailability.Status) {
        switch status {
        case .installed: self = .installed
        case .supported: self = .downloadable
        case .unsupported: self = .unsupported
        @unknown default: self = .unsupported
        }
    }
}

/// App-wide state: the chosen study language and the translation pack status of each language.
@Observable
final class AppState {
    private static let languageKey = "studyLanguage"

    var language: StudyLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey) }
    }
    /// True until the user has picked a language once.
    var needsLanguageChoice: Bool
    private(set) var statuses: [StudyLanguage: PackStatus] = [:]
    /// Set by `openStory(id:)`; `RootView` consumes it by switching to Library and pushing the story.
    var pendingStoryID: UUID?

    /// Ask the app shell to open a story from anywhere (e.g. Saved Words).
    func openStory(id: UUID) { pendingStoryID = id }

    let nativeLanguage = StudyLanguage.nativeLanguage

    init() {
        let stored = UserDefaults.standard.string(forKey: Self.languageKey).flatMap(StudyLanguage.init)
        language = stored ?? .spanish
        needsLanguageChoice = stored == nil
    }

    func status(of language: StudyLanguage) -> PackStatus {
        statuses[language] ?? .unknown
    }

    var isCurrentLanguageInstalled: Bool { status(of: language) == .installed }

    func refreshStatuses() async {
        let availability = LanguageAvailability()
        for language in StudyLanguage.allCases {
            let status = await availability.status(from: language.localeLanguage, to: nativeLanguage)
            statuses[language] = PackStatus(status)
        }
    }
}
