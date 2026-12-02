import Foundation
import Observation
import Translation

/// Whether Dutch can be translated on this device.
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

/// App-wide state: whether the Dutch translation pack is installed, onboarding, and navigation
/// requests.
///
/// Dependencies (settings storage, pack status lookup, translator creation) are injected so tests
/// and UI-testing mode can run without real translation packs. The defaults are the real ones.
@Observable
final class AppState {
    typealias StatusProvider = (_ target: Locale.Language) async -> PackStatus
    typealias TranslatorFactory = (_ target: Locale.Language) -> any Translator

    static let onboardingKey = "hasSeenOnboarding"

    /// The Dutch → `translationTarget` pack's status.
    private(set) var packStatus: PackStatus = .unknown
    var isDutchInstalled: Bool { packStatus == .installed }

    /// Set by `openStory(id:)`; `RootView` consumes it by switching to Library and pushing the story.
    var pendingStoryID: UUID?
    /// Where to open the pending story (its page and paragraph); nil resumes the reading position.
    var pendingStoryLocation: StoryLocation?

    /// The theme of the story open in the reader, if any. While set, it decides the window's
    /// light/dark appearance (title bar included) instead of the global theme.
    var activeReaderTheme: ReaderTheme?

    /// Ask the app shell to open a story from anywhere (e.g. the Study List). With a location, the
    /// reader opens on that page and paragraph; without one it resumes where the learner left off.
    func openStory(id: UUID, at location: StoryLocation? = nil) {
        pendingStoryLocation = location
        pendingStoryID = id
    }

    // MARK: Onboarding

    /// Whether the first-run tips have been seen (or skipped). Persisted.
    var hasSeenOnboarding: Bool {
        didSet { defaults.set(hasSeenOnboarding, forKey: Self.onboardingKey) }
    }

    /// The user asked to see the tips again ("Show Tips"). Not persisted.
    private(set) var tipsRequested = false

    /// The tips are shown once the reader is usable: the Dutch pack is installed.
    var shouldShowOnboarding: Bool {
        (!hasSeenOnboarding || tipsRequested) && isDutchInstalled
    }

    func showTips() { tipsRequested = true }

    /// Called when the tips are finished or dismissed.
    func finishOnboarding() {
        hasSeenOnboarding = true
        tipsRequested = false
    }

    /// The language translations are shown in.
    let translationTarget: Locale.Language

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let statusProvider: StatusProvider
    @ObservationIgnored private let translatorFactory: TranslatorFactory

    init(defaults: UserDefaults = .standard,
         translationTarget: Locale.Language = Dutch.translationTarget,
         statusProvider: @escaping StatusProvider = AppState.systemStatus,
         translatorFactory: @escaping TranslatorFactory = { TranslationService(target: $0) }) {
        self.defaults = defaults
        self.translationTarget = translationTarget
        self.statusProvider = statusProvider
        self.translatorFactory = translatorFactory
        hasSeenOnboarding = defaults.bool(forKey: Self.onboardingKey)
    }

    func refreshStatus() async {
        packStatus = await statusProvider(translationTarget)
    }

    /// A translator from Dutch into the user's language, for one reader.
    func makeTranslator() -> any Translator {
        translatorFactory(translationTarget)
    }

    /// The real pack status from the Translation framework.
    static func systemStatus(target: Locale.Language) async -> PackStatus {
        PackStatus(await LanguageAvailability().status(from: Dutch.language, to: target))
    }
}
