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
        status: PackStatus = .installed,
        target: Locale.Language = Locale.Language(identifier: "en"),
        factory: AppState.TranslatorFactory? = nil
    ) -> AppState {
        AppState(defaults: defaults,
                 translationTarget: target,
                 statusProvider: { _ in status },
                 translatorFactory: factory ?? { _ in FakeTranslator() })
    }

    @Test func statusIsUnknownUntilRefreshed() {
        let state = makeState(status: .installed)
        #expect(state.packStatus == .unknown)
        #expect(!state.isDutchInstalled)
    }

    @Test(arguments: [PackStatus.installed, .downloadable, .unsupported])
    func refreshUsesTheProvider(_ status: PackStatus) async {
        let state = makeState(status: status)
        await state.refreshStatus()
        #expect(state.packStatus == status)
        #expect(state.isDutchInstalled == (status == .installed))
    }

    @Test func refreshAsksAboutTheTranslationTarget() async {
        var asked: [String?] = []
        let state = AppState(defaults: defaults, translationTarget: Locale.Language(identifier: "de"),
                             statusProvider: { target in
                                 asked.append(target.languageCode?.identifier)
                                 return .installed
                             },
                             translatorFactory: { _ in FakeTranslator() })
        await state.refreshStatus()
        #expect(asked == ["de"])
    }

    @Test func refreshPicksUpAPackInstalledLater() async {
        var status = PackStatus.downloadable
        let state = AppState(defaults: defaults, translationTarget: Locale.Language(identifier: "en"),
                             statusProvider: { _ in status },
                             translatorFactory: { _ in FakeTranslator() })
        await state.refreshStatus()
        #expect(!state.isDutchInstalled)
        status = .installed
        await state.refreshStatus()
        #expect(state.isDutchInstalled)
    }

    @Test func makeTranslatorPassesTranslationTarget() {
        var targets: [String?] = []
        let fake = FakeTranslator()
        let state = makeState(target: Locale.Language(identifier: "fr"), factory: { target in
            targets.append(target.languageCode?.identifier)
            return fake
        })
        let translator = state.makeTranslator()
        #expect(translator === fake)
        #expect(targets == ["fr"])
    }

    @Test func translationTargetIsNeverDutch() {
        #expect(Dutch.translationTarget.languageCode?.identifier != Dutch.code)
    }

    @Test func openStorySetsPendingID() {
        let state = makeState()
        #expect(state.pendingStoryID == nil)
        let id = UUID()
        state.openStory(id: id)
        #expect(state.pendingStoryID == id)
    }
}
