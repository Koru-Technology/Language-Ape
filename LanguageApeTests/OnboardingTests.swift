import Foundation
import Testing
@testable import LanguageApe

/// First-run tips: when they show, persisting that they were seen, and "Show Tips".
struct OnboardingTests {
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: "OnboardingTests-\(UUID().uuidString)")!
    }

    private func makeState(packs: PackStatus = .installed) async -> AppState {
        let state = AppState(defaults: defaults, translationTarget: Locale.Language(identifier: "en"),
                             statusProvider: { _ in packs },
                             translatorFactory: { _ in FakeTranslator() })
        await state.refreshStatus()
        return state
    }

    @Test func showsOnFirstRunOnceDutchIsReady() async {
        let state = await makeState()
        #expect(!state.hasSeenOnboarding)
        #expect(state.shouldShowOnboarding)
    }

    @Test(arguments: [PackStatus.downloadable, .unsupported, .unknown])
    func waitsForInstalledPack(_ packs: PackStatus) async {
        let state = await makeState(packs: packs)
        #expect(!state.shouldShowOnboarding)
    }

    @Test func finishingPersistsAcrossLaunches() async {
        let state = await makeState()
        state.finishOnboarding()
        #expect(state.hasSeenOnboarding)
        #expect(!state.shouldShowOnboarding)
        #expect(defaults.bool(forKey: AppState.onboardingKey))

        let relaunched = await makeState()
        #expect(relaunched.hasSeenOnboarding)
        #expect(!relaunched.shouldShowOnboarding)
    }

    @Test func showTipsShowsAgainWithoutResettingTheFlag() async {
        let state = await makeState()
        state.finishOnboarding()
        state.showTips()
        #expect(state.shouldShowOnboarding)
        state.finishOnboarding()
        #expect(!state.shouldShowOnboarding)
        #expect(state.hasSeenOnboarding)
    }

    @Test func stepsHaveCopyForBothPlatforms() {
        for step in OnboardingStep.allCases {
            for platform in [OnboardingStep.Platform.touch, .pointer] {
                #expect(!step.title(for: platform).isEmpty)
                #expect(!step.message(for: platform).isEmpty)
            }
        }
        #expect(OnboardingStep.tap.title(for: .touch) == "Tap a word")
        #expect(OnboardingStep.tap.title(for: .pointer) == "Click a word")
        #expect(OnboardingStep.drag.message(for: .touch).contains("hold"))
        #expect(OnboardingStep.drag.message(for: .pointer).contains("drag"))
        #expect(OnboardingStep.allCases.last?.isLast == true)
        #expect(OnboardingStep.tap.isLast == false)
    }
}
