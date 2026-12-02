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
///
/// Dependencies (settings storage, pack status lookup, translator creation) are injected so tests
/// and UI-testing mode can run without real translation packs. The defaults are the real ones.
@Observable
final class AppState {
    typealias StatusProvider = (_ language: StudyLanguage, _ native: Locale.Language) async -> PackStatus
    typealias TranslatorFactory = (_ source: StudyLanguage, _ target: Locale.Language) -> any Translator

    static let languageKey = "studyLanguage"
    static let onboardingKey = "hasSeenOnboarding"

    var language: StudyLanguage {
        didSet { defaults.set(language.rawValue, forKey: Self.languageKey) }
    }
    /// True until the user has picked a language once.
    var needsLanguageChoice: Bool
    private(set) var statuses: [StudyLanguage: PackStatus] = [:]
    /// Set by `openStory(id:)`; `RootView` consumes it by switching to Library and pushing the story.
    var pendingStoryID: UUID?

    /// Ask the app shell to open a story from anywhere (e.g. Saved Words).
    func openStory(id: UUID) { pendingStoryID = id }

    // MARK: Onboarding

    /// Whether the first-run tips have been seen (or skipped). Persisted.
    var hasSeenOnboarding: Bool {
        didSet { defaults.set(hasSeenOnboarding, forKey: Self.onboardingKey) }
    }
    /// The user asked to see the tips again ("Show Tips"). Not persisted.
    private(set) var tipsRequested = false

    /// The tips are shown once the reader is usable: a language is chosen and its pack installed.
    var shouldShowOnboarding: Bool {
        (!hasSeenOnboarding || tipsRequested) && !needsLanguageChoice && isCurrentLanguageInstalled
    }

    func showTips() { tipsRequested = true }

    /// Called when the tips are finished or dismissed.
    func finishOnboarding() {
        hasSeenOnboarding = true
        tipsRequested = false
    }

    let nativeLanguage: Locale.Language

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let statusProvider: StatusProvider
    @ObservationIgnored private let translatorFactory: TranslatorFactory

    init(defaults: UserDefaults = .standard,
         nativeLanguage: Locale.Language = StudyLanguage.nativeLanguage,
         statusProvider: @escaping StatusProvider = AppState.systemStatus,
         translatorFactory: @escaping TranslatorFactory = { TranslationService(source: $0, target: $1) }) {
        self.defaults = defaults
        self.nativeLanguage = nativeLanguage
        self.statusProvider = statusProvider
        self.translatorFactory = translatorFactory
        let stored = defaults.string(forKey: Self.languageKey).flatMap(StudyLanguage.init)
        language = stored ?? .spanish
        needsLanguageChoice = stored == nil
        hasSeenOnboarding = defaults.bool(forKey: Self.onboardingKey)
    }

    func status(of language: StudyLanguage) -> PackStatus {
        statuses[language] ?? .unknown
    }

    var isCurrentLanguageInstalled: Bool { status(of: language) == .installed }

    func refreshStatuses() async {
        for language in StudyLanguage.allCases {
            statuses[language] = await statusProvider(language, nativeLanguage)
        }
    }

    /// A translator from `source` into the user's language, for one reader.
    func makeTranslator(for source: StudyLanguage) -> any Translator {
        translatorFactory(source, nativeLanguage)
    }

    /// The real pack status from the Translation framework.
    static func systemStatus(of language: StudyLanguage, native: Locale.Language) async -> PackStatus {
        PackStatus(await LanguageAvailability().status(from: language.localeLanguage, to: native))
    }
}
