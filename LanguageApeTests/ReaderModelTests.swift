import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Exercises `ReaderModel` with a `FakeTranslator` and a synthetic layout:
/// paragraph p sits on its own line at y = p * 30 (height 20); word k of a paragraph spans
/// x = k*60 ..< k*60 + 50.
struct ReaderModelTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
    }

    // MARK: - Helpers

    private func makeModel(_ pages: [String], title: String = "Verhaal",
                           translator: FakeTranslator = FakeTranslator()) -> ReaderModel {
        let story = Story(title: title)
        context.insert(story)
        for text in pages { story.appendPage(text: text, imageData: nil) }
        let model = ReaderModel(story: story, translator: translator)
        model.rebuildPage()
        layOut(model)
        return model
    }

    /// Install synthetic word frames for the current page (rebuildPage clears them).
    private func layOut(_ model: ReaderModel) {
        guard let page = model.page else { return }
        var frames: [Int: CGRect] = [:]
        for (p, indices) in page.paragraphs.enumerated() {
            let words = indices.filter { page.tokens[$0].isWord }
            for (k, index) in words.enumerated() {
                frames[index] = CGRect(x: CGFloat(k) * 60, y: CGFloat(p) * 30, width: 50, height: 20)
            }
        }
        model.frames.frames = frames
    }

    private func point(paragraph p: Int = 0, word k: Int) -> CGPoint {
        CGPoint(x: CGFloat(k) * 60 + 25, y: CGFloat(p) * 30 + 10)
    }

    private func tokenIndex(of word: String, in model: ReaderModel) throws -> Int {
        let page = try #require(model.page)
        return try #require(page.tokens.firstIndex { $0.isWord && $0.text == word })
    }

    private func settle(_ model: ReaderModel) async {
        await model.translationTask?.value
    }

    private func savedWords() throws -> [SavedWord] {
        try context.fetch(FetchDescriptor<SavedWord>())
    }

    // MARK: - Tap

    @Test func tapSelectsWordAndTranslates() async throws {
        let model = makeModel(["Hallo mooie wereld."])
        model.tap(at: point(word: 1))

        #expect(model.selection?.selectedText == "mooie")
        #expect(model.card?.phase == .loading)
        #expect(model.card?.context == "Hallo mooie wereld.")
        await settle(model)
        #expect(model.card?.source == "mooie")
        #expect(model.card?.phase == .translated("EN(mooie)"))
        #expect(model.card?.translation == "EN(mooie)")
        #expect(model.selectionRect == CGRect(x: 60, y: 0, width: 50, height: 20))
    }

    @Test func cachedTranslationSkipsLoading() async throws {
        let translator = FakeTranslator()
        let model = makeModel(["Hallo mooie wereld."], translator: translator)
        model.tap(at: point(word: 0))
        await settle(model)
        model.closeCard()

        model.tap(at: point(word: 0))
        #expect(model.card?.phase == .translated("EN(Hallo)"))
        #expect(model.translationTask == nil)
        #expect(translator.requests == ["Hallo"])
    }

    @Test func tapOffWordsClosesCard() async throws {
        let model = makeModel(["Hallo mooie wereld."])
        model.tap(at: point(word: 0))
        await settle(model)
        #expect(model.card != nil)

        model.tap(at: CGPoint(x: 10, y: 500))
        #expect(model.card == nil)
        #expect(model.selection?.selection == nil)
        #expect(model.selectionRect == nil)
    }

    @Test func closeCardClearsSelection() async throws {
        let model = makeModel(["Hallo mooie wereld."])
        model.tap(at: point(word: 2))
        model.closeCard()
        #expect(model.card == nil)
        #expect(model.selection?.selection == nil)
    }

    // MARK: - Drag

    @Test func dragForwardSelectsPhraseThenTranslatesOnEnd() async throws {
        let translator = FakeTranslator()
        let model = makeModel(["Hallo mooie wereld vandaag."], translator: translator)
        model.dragChanged(start: point(word: 0), location: point(word: 1))
        #expect(model.card?.phase == .selecting)
        #expect(model.card?.source == "Hallo mooie")
        model.dragChanged(start: point(word: 0), location: point(word: 2))
        #expect(model.card?.source == "Hallo mooie wereld")
        #expect(model.selection?.isDragging == true)
        #expect(translator.requests.isEmpty)

        model.dragEnded()
        #expect(model.selection?.isDragging == false)
        await settle(model)
        #expect(model.card?.phase == .translated("EN(Hallo mooie wereld)"))
        #expect(translator.requests == ["Hallo mooie wereld"])
    }

    @Test func dragBackwardSelectsSamePhrase() async throws {
        let model = makeModel(["Hallo mooie wereld vandaag."])
        model.dragChanged(start: point(word: 3), location: point(word: 1))
        #expect(model.card?.source == "mooie wereld vandaag")
        model.dragEnded()
        await settle(model)
        #expect(model.card?.phase == .translated("EN(mooie wereld vandaag)"))
    }

    @Test func dragEndedWithoutDragDoesNothing() {
        let translator = FakeTranslator()
        let model = makeModel(["Hallo mooie."], translator: translator)
        model.dragEnded()
        #expect(model.card == nil)
        #expect(translator.requests.isEmpty)
    }

    // MARK: - Failures

    @Test func notInstalledShowsInstallSheet() async throws {
        let model = makeModel(["Hallo mooie."], translator: FakeTranslator(failure: .notInstalled))
        model.tap(at: point(word: 0))
        await settle(model)
        #expect(model.showInstallSheet)
        #expect(model.card?.phase == .failed("\(Dutch.displayName) isn't downloaded."))
    }

    @Test func otherFailureShowsMessage() async throws {
        let model = makeModel(["Hallo mooie."], translator: FakeTranslator(failure: .other("Boom")))
        model.tap(at: point(word: 1))
        await settle(model)
        #expect(model.card?.phase == .failed("Boom"))
        #expect(model.card?.translation == nil)
        #expect(!model.showInstallSheet)
    }

    @Test func retryAfterFailureTranslates() async throws {
        let translator = FakeTranslator(failure: .other("Boom"))
        let model = makeModel(["Hallo mooie."], translator: translator)
        model.tap(at: point(word: 1))
        await settle(model)
        #expect(model.card?.phase == .failed("Boom"))

        translator.failure = nil
        model.translateSelection()
        await settle(model)
        #expect(model.card?.phase == .translated("EN(mooie)"))
        #expect(translator.requests == ["mooie", "mooie"])
    }

    @Test func staleTranslationIsIgnored() async throws {
        let translator = FakeTranslator(delay: .milliseconds(30))
        let model = makeModel(["Hallo mooie wereld."], translator: translator)
        model.tap(at: point(word: 0))
        let first = model.translationTask
        model.tap(at: point(word: 2))
        await first?.value
        await settle(model)
        #expect(model.card?.source == "wereld")
        #expect(model.card?.phase == .translated("EN(wereld)"))
    }

    @Test func dragCancelsPendingTranslation() async throws {
        let translator = FakeTranslator(delay: .milliseconds(30))
        let model = makeModel(["Hallo mooie wereld."], translator: translator)
        model.tap(at: point(word: 0))
        let pending = model.translationTask
        model.dragChanged(start: point(word: 1), location: point(word: 2))
        await pending?.value
        #expect(model.card?.source == "mooie wereld")
        #expect(model.card?.phase == .selecting)
    }

    // MARK: - Saving

    @Test func toggleSaveSavesThenRemoves() async throws {
        let model = makeModel(["Hallo mooie. Dag vriend."])
        model.tap(at: point(word: 1))
        await settle(model)
        let card = try #require(model.card)

        model.toggleSave(card, in: context)
        let saved = try savedWords()
        #expect(saved.count == 1)
        let word = try #require(saved.first)
        #expect(word.term == "mooie")
        #expect(word.translation == "EN(mooie)")
        #expect(word.context == "Hallo mooie.")
        #expect(word.storyID == model.story.id)
        #expect(word.languageCode == "nl")
        #expect(model.isSaved(card, savedKeys: Set(saved.map(\.key))))

        model.toggleSave(card, in: context)
        #expect(try savedWords().isEmpty)
        #expect(!model.isSaved(card, savedKeys: []))
    }

    @Test func toggleSaveWithoutTranslationDoesNotSave() throws {
        let model = makeModel(["Hallo mooie."], translator: FakeTranslator(delay: .milliseconds(30)))
        model.tap(at: point(word: 0))
        let card = try #require(model.card)
        #expect(card.phase == .loading)
        model.toggleSave(card, in: context)
        #expect(try savedWords().isEmpty)
    }

    @Test func toggleSaveRemovesWordSavedWithDifferentCase() async throws {
        let model = makeModel(["Hallo mooie."])
        SavedWord.upsert(term: "HALLO", translation: "hi", context: "", storyID: nil, in: context)
        model.tap(at: point(word: 0))
        await settle(model)
        let card = try #require(model.card)
        #expect(model.isSaved(card, savedKeys: Set(try savedWords().map(\.key))))
        model.toggleSave(card, in: context)
        #expect(try savedWords().isEmpty)
    }

    @Test func savedTermsAreHighlighted() throws {
        let model = makeModel(["Hallo mooie wereld vandaag. Het hotel."])
        #expect(model.highlighted.isEmpty)
        model.updateSavedTerms(["mooie", "wereld vandaag", "het"])

        let page = try #require(model.page)
        let mooie = try tokenIndex(of: "mooie", in: model)
        let wereld = try tokenIndex(of: "wereld", in: model)
        let vandaag = try tokenIndex(of: "vandaag", in: model)
        let el = try tokenIndex(of: "Het", in: model)
        var expected: Set<Int> = [mooie, el]
        expected.formUnion(wereld...vandaag)   // includes the space inside the phrase
        #expect(model.highlighted == expected)
        #expect(!model.highlighted.contains(try tokenIndex(of: "hotel", in: model)))
        #expect(page.tokens[wereld + 1].text == " ")

        model.updateSavedTerms([])
        #expect(model.highlighted.isEmpty)
    }

    @Test func highlightsSurvivePageChanges() throws {
        let model = makeModel(["Hallo mooie.", "Andere mooie."])
        model.updateSavedTerms(["mooie"])
        model.goForward()
        model.rebuildPage()
        #expect(model.highlighted == [try tokenIndex(of: "mooie", in: model)])
    }

    // MARK: - Pages

    @Test func rebuildStripsTitleAndPageNumbers() throws {
        let model = makeModel(["De reis\n\nHallo mooie.\n\n12"], title: "De reis")
        #expect(model.page?.text == "Hallo mooie.")
    }

    @Test func rebuildKeepsTitleSentenceInBody() throws {
        let model = makeModel(["De reis.\n\nHallo mooie."], title: "De reis")
        #expect(model.page?.text == "De reis.\n\nHallo mooie.")
    }

    @Test func rebuildClearsCardAndFrames() async throws {
        let model = makeModel(["Hallo mooie.", "Dag."])
        model.tap(at: point(word: 0))
        await settle(model)
        model.goForward()
        model.rebuildPage()
        #expect(model.card == nil)
        #expect(model.frames.frames.isEmpty)
        #expect(model.page?.text == "Dag.")
    }

    @Test func rebuildClampsIndexWhenPagesShrink() throws {
        let model = makeModel(["Een.", "Twee.", "Drie."])
        model.pageIndex = 2
        model.rebuildPage()
        #expect(model.page?.text == "Drie.")

        let last = try #require(model.story.sortedPages.last)
        model.story.pages?.removeAll { $0 === last }
        context.delete(last)
        model.rebuildPage()
        #expect(model.pageIndex == 1)
        #expect(model.page?.text == "Twee.")
    }

    @Test func storyWithoutPagesHasNoPage() {
        let model = makeModel([])
        #expect(model.page == nil)
        #expect(model.selection == nil)
        #expect(model.currentPage == nil)
        model.tap(at: point(word: 0))
        #expect(model.card == nil)
    }

    @Test func pageNavigation() {
        let model = makeModel(["Een.", "Twee.", "Drie."])
        #expect(!model.canGoBack)
        #expect(model.canGoForward)
        model.goBack()
        #expect(model.pageIndex == 0)

        model.goForward()
        model.goForward()
        #expect(model.pageIndex == 2)
        #expect(model.canGoBack)
        #expect(!model.canGoForward)
        model.goForward()
        #expect(model.pageIndex == 2)
        #expect(model.currentPage?.text == "Drie.")

        model.goBack()
        #expect(model.pageIndex == 1)
    }

    @Test func singlePageCannotNavigate() {
        let model = makeModel(["Een."])
        #expect(!model.canGoBack)
        #expect(!model.canGoForward)
    }

    @Test func pageCountChangedJumpsToNewPage() {
        let model = makeModel(["Een.", "Twee."])
        model.pageCountChanged(from: 1, to: 2)
        #expect(model.pageIndex == 1)
        model.pageCountChanged(from: 2, to: 1)
        #expect(model.pageIndex == 1)
    }

    @Test func didAppearSetsLastOpened() {
        let model = makeModel(["Een."])
        #expect(model.story.lastOpenedAt == nil)
        let before = Date.now
        model.didAppear()
        let opened = model.story.lastOpenedAt
        #expect(opened != nil)
        #expect(opened! >= before)
    }

    // MARK: - Sample story

    @Test func sampleStoryTapTranslatesFirstWord() async throws {
        let sample = SampleStories.market
        let model = makeModel([sample.text], title: sample.title)
        let page = try #require(model.page)
        let firstWordIndex = try #require(page.tokens.firstIndex { $0.isWord })
        #expect(page.tokens[firstWordIndex].text == "Elke")

        model.tap(at: point(word: 0))
        #expect(model.selection?.selection == firstWordIndex...firstWordIndex)
        await settle(model)
        #expect(model.card?.phase == .translated("EN(Elke)"))
    }

    @Test func accentedWordsAreSelectedWhole() async throws {
        let model = makeModel(["Ze drinkt één kop koffie in het café."])
        let page = try #require(model.page)
        let words = page.tokens.filter(\.isWord).map(\.text)
        #expect(words.contains("één"))
        #expect(words.contains("café"))
        model.dragChanged(start: point(word: 2), location: point(word: 4))
        #expect(model.card?.source == "één kop koffie")
    }
}
