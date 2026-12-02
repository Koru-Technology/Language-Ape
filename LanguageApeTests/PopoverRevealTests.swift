import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// The popover's reveal flow (`PopoverRevealMode`): hidden behind the book button, or shown right away.
/// Same synthetic layout as `ReaderModelTests`: word k of paragraph p spans x = k*60 ..< k*60+50, y = p*30.
struct PopoverRevealTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
    }

    private func makeModel(_ text: String = "Hallo wereld vandaag.", mode: PopoverRevealMode,
                           translator: FakeTranslator = FakeTranslator()) -> ReaderModel {
        let story = Story(title: "Verhaal")
        context.insert(story)
        story.appendPage(text: text, imageData: nil)
        let model = ReaderModel(story: story, translator: translator)
        model.revealMode = mode
        model.rebuildPage()
        if let page = model.page {
            let words = page.paragraphs[0].filter { page.tokens[$0].isWord }
            model.frames.frames = Dictionary(uniqueKeysWithValues: words.enumerated().map { k, index in
                (index, CGRect(x: CGFloat(k) * 60, y: 0, width: 50, height: 20))
            })
        }
        return model
    }

    private func tap(_ model: ReaderModel, word k: Int) {
        model.tap(at: CGPoint(x: CGFloat(k) * 60 + 25, y: 10))
    }

    private func savedTerms() throws -> [String] {
        try context.fetch(FetchDescriptor<SavedWord>()).map(\.term)
    }

    @Test func newUsersHideTheTranslation() {
        #expect(PopoverRevealMode.default == .hidden)
    }

    @Test func hiddenModeStartsHiddenButStillTranslates() async {
        let model = makeModel(mode: .hidden)
        tap(model, word: 1)
        #expect(model.card?.isRevealed == false)
        await model.translationTask?.value
        #expect(model.card?.translation == "EN(wereld)", "Translated in the background so revealing is instant")
        #expect(model.card?.isRevealed == false)
    }

    @Test func revealShowsTheTranslation() async {
        let model = makeModel(mode: .hidden)
        tap(model, word: 1)
        await model.translationTask?.value
        model.revealTranslation()
        #expect(model.card?.isRevealed == true)
        #expect(model.card?.translation == "EN(wereld)")
    }

    @Test func newSelectionHidesAgain() async {
        let model = makeModel(mode: .hidden)
        tap(model, word: 1)
        model.revealTranslation()
        tap(model, word: 2)
        #expect(model.card?.source == "vandaag")
        #expect(model.card?.isRevealed == false)
    }

    @Test func dragEndStartsHidden() async {
        let model = makeModel(mode: .hidden)
        model.dragChanged(start: CGPoint(x: 25, y: 10), location: CGPoint(x: 85, y: 10))
        #expect(model.card?.phase == .selecting)
        model.dragEnded()
        #expect(model.card?.source == "Hallo wereld")
        #expect(model.card?.isRevealed == false)
    }

    @Test func immediateModeIsAlwaysRevealed() async {
        let model = makeModel(mode: .immediate)
        tap(model, word: 1)
        #expect(model.card?.isRevealed == true)
        await model.translationTask?.value
        #expect(model.card?.translation == "EN(wereld)")
    }

    @Test func revealSurvivesRetry() async {
        let translator = FakeTranslator(failure: .other("Offline"))
        let model = makeModel(mode: .hidden, translator: translator)
        tap(model, word: 1)
        await model.translationTask?.value
        model.revealTranslation()
        translator.failure = nil
        model.retryTranslation()
        await model.translationTask?.value
        #expect(model.card?.isRevealed == true)
        #expect(model.card?.translation == "EN(wereld)")
    }

    @Test func starBeforeTheTranslationSavesWhenItArrives() async throws {
        let model = makeModel(mode: .hidden, translator: FakeTranslator(delay: .milliseconds(30)))
        tap(model, word: 1)
        #expect(model.card?.phase == .loading)
        model.saveTapped(in: context)
        #expect(model.card?.savePending == true)
        #expect(try savedTerms().isEmpty, "Never saved with an empty translation")
        await model.translationTask?.value
        #expect(model.card?.savePending == false)
        let saved = try context.fetch(FetchDescriptor<SavedWord>())
        #expect(saved.map(\.term) == ["wereld"])
        #expect(saved.first?.translation == "EN(wereld)")
    }

    @Test func starAfterTheTranslationSavesRightAway() async throws {
        let model = makeModel(mode: .hidden)
        tap(model, word: 1)
        await model.translationTask?.value
        model.saveTapped(in: context)
        #expect(try savedTerms() == ["wereld"])
        model.saveTapped(in: context)
        #expect(try savedTerms().isEmpty, "A second tap removes it")
    }

    @Test func pendingSaveIsDroppedOnNewSelection() async throws {
        let model = makeModel(mode: .hidden, translator: FakeTranslator(delay: .milliseconds(30)))
        tap(model, word: 1)
        model.saveTapped(in: context)
        tap(model, word: 2)
        await model.translationTask?.value
        #expect(try savedTerms().isEmpty, "The star was for another word")
    }

    @Test func pendingSaveIsDroppedWhenTranslationFails() async throws {
        let model = makeModel(mode: .hidden, translator: FakeTranslator(failure: .other("Offline"), delay: .milliseconds(20)))
        tap(model, word: 1)
        model.saveTapped(in: context)
        await model.translationTask?.value
        #expect(model.card?.savePending == false)
        #expect(try savedTerms().isEmpty)
    }

    @Test func removingASavedWordWorksBeforeTheTranslation() async throws {
        let model = makeModel(mode: .hidden, translator: FakeTranslator(delay: .milliseconds(30)))
        SavedWord.upsert(term: "wereld", translation: "world", context: "", storyID: nil, in: context)
        tap(model, word: 1)
        model.saveTapped(in: context)
        #expect(try savedTerms().isEmpty)
        await model.translationTask?.value
        #expect(try savedTerms().isEmpty, "Nothing re-saved after removing")
    }
}
