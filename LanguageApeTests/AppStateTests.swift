import Foundation
import Testing
@testable import LanguageApe

struct AppStateTests {
    let defaults: UserDefaults
    let suiteName = "AppStateTests.\(UUID().uuidString)"

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    private func makeState(
        statuses: [StudyLanguage: PackStatus] = [:],
        native: Locale.Language = Locale.Language(identifier: "en"),
        factory: AppState.TranslatorFactory? = nil
    ) -> AppState {
        AppState(defaults: defaults,
                 nativeLanguage: native,
                 statusProvider: { language, _ in statuses[language] ?? .unsupported },
                 translatorFactory: factory ?? { _, _ in FakeTranslator() })
    }

    @Test func firstLaunchNeedsLanguageChoice() {
        let state = makeState()
        #expect(state.needsLanguageChoice)
        #expect(state.language == .spanish)
    }

    @Test func storedLanguageIsRestored() {
        defaults.set("ja", forKey: AppState.languageKey)
        let state = makeState()
        #expect(!state.needsLanguageChoice)
        #expect(state.language == .japanese)
    }

    @Test func invalidStoredLanguageCountsAsFirstLaunch() {
        defaults.set("xx", forKey: AppState.languageKey)
        let state = makeState()
        #expect(state.needsLanguageChoice)
        #expect(state.language == .spanish)
    }

    @Test func settingLanguagePersists() {
        let state = makeState()
        state.language = .dutch
        #expect(defaults.string(forKey: AppState.languageKey) == "nl")
        #expect(makeState().language == .dutch)
    }

    @Test func statusesAreUnknownUntilRefreshed() {
        let state = makeState(statuses: [.spanish: .installed])
        for language in StudyLanguage.allCases {
            #expect(state.status(of: language) == .unknown)
        }
        #expect(!state.isCurrentLanguageInstalled)
    }

    @Test func refreshUsesProviderForEveryLanguage() async {
        let native = Locale.Language(identifier: "de")
        var asked: [(StudyLanguage, String?)] = []
        let state = AppState(defaults: defaults, nativeLanguage: native,
                             statusProvider: { language, target in
                                 asked.append((language, target.languageCode?.identifier))
                                 return switch language {
                                 case .spanish: .installed
                                 case .dutch: .downloadable
                                 case .japanese: .unsupported
                                 }
                             },
                             translatorFactory: { _, _ in FakeTranslator() })
        await state.refreshStatuses()

        #expect(Set(asked.map(\.0)) == Set(StudyLanguage.allCases))
        #expect(asked.allSatisfy { $0.1 == "de" })
        #expect(state.status(of: .spanish) == .installed)
        #expect(state.status(of: .dutch) == .downloadable)
        #expect(state.status(of: .japanese) == .unsupported)
    }

    @Test func currentLanguageInstalledFollowsSelection() async {
        let state = makeState(statuses: [.spanish: .installed, .dutch: .downloadable])
        await state.refreshStatuses()
        state.language = .spanish
        #expect(state.isCurrentLanguageInstalled)
        state.language = .dutch
        #expect(!state.isCurrentLanguageInstalled)
    }

    @Test func makeTranslatorPassesSourceAndNativeLanguage() {
        var calls: [(StudyLanguage, String?)] = []
        let fake = FakeTranslator()
        let state = makeState(native: Locale.Language(identifier: "fr"), factory: { source, target in
            calls.append((source, target.languageCode?.identifier))
            return fake
        })
        let translator = state.makeTranslator(for: .japanese)
        #expect(translator === fake)
        #expect(calls.count == 1)
        #expect(calls.first?.0 == .japanese)
        #expect(calls.first?.1 == "fr")
    }

    @Test func openStorySetsPendingID() {
        let state = makeState()
        #expect(state.pendingStoryID == nil)
        let id = UUID()
        state.openStory(id: id)
        #expect(state.pendingStoryID == id)
    }
}
