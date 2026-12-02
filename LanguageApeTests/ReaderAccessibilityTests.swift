import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Keyboard word stepping, VoiceOver paragraph elements and the photo-panel layout rules.
struct ReaderAccessibilityTests {
    let container: ModelContainer

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
    }

    private func makeModel(_ text: String, translator: FakeTranslator = FakeTranslator()) -> ReaderModel {
        let story = Story(title: "Verhaal")
        container.mainContext.insert(story)
        story.appendPage(text: text, imageData: nil)
        let model = ReaderModel(story: story, translator: translator)
        model.rebuildPage()
        return model
    }

    private func word(_ text: String, in model: ReaderModel) throws -> Int {
        let page = try #require(model.page)
        return try #require(page.tokens.firstIndex { $0.isWord && $0.text == text })
    }

    private func selected(_ model: ReaderModel) -> String? { model.selection?.selectedText }

    // MARK: - Keyboard stepping

    @Test func nextWordWithNothingSelectedSelectsTheFirstWord() async {
        let model = makeModel("Hallo mooie wereld.")
        model.moveSelection(by: 1)
        #expect(selected(model) == "Hallo")
        await model.translationTask?.value
        #expect(model.card?.phase == .translated("EN(Hallo)"))
    }

    @Test func previousWordWithNothingSelectedSelectsTheLastWord() {
        let model = makeModel("Hallo mooie wereld.")
        model.moveSelection(by: -1)
        #expect(selected(model) == "wereld")
    }

    @Test func stepsForwardAndBackSkippingPunctuationAndParagraphBreaks() {
        let model = makeModel("Hallo, wereld.\n\nDag vriend.")
        model.moveSelection(by: 1)
        model.moveSelection(by: 1)
        #expect(selected(model) == "wereld")
        model.moveSelection(by: 1)
        #expect(selected(model) == "Dag")
        model.moveSelection(by: -1)
        #expect(selected(model) == "wereld")
    }

    @Test func stepsStopAtThePageEdges() {
        let model = makeModel("Hallo wereld.")
        model.moveSelection(by: -1)                 // last word
        model.moveSelection(by: 1)
        #expect(selected(model) == "wereld")
        model.moveSelection(by: -1)
        model.moveSelection(by: -1)
        #expect(selected(model) == "Hallo")
    }

    @Test func steppingFromAPhraseUsesItsEnds() throws {
        let model = makeModel("een twee drie vier vijf")
        model.selectTokens(try word("twee", in: model)...(try word("vier", in: model)))
        #expect(selected(model) == "twee drie vier")
        model.moveSelection(by: 1)
        #expect(selected(model) == "vijf")
        model.selectTokens(try word("twee", in: model)...(try word("vier", in: model)))
        model.moveSelection(by: -1)
        #expect(selected(model) == "een")
    }

    @Test func steppingWithinAParagraphStaysInIt() throws {
        let model = makeModel("Hallo wereld.\n\nDag vriend.")
        let page = try #require(model.page)
        let second = page.paragraphs[1]
        model.moveSelection(by: 1, within: second)
        #expect(selected(model) == "Dag")
        model.moveSelection(by: 1, within: second)
        model.moveSelection(by: 1, within: second)
        #expect(selected(model) == "vriend")

        // A selection outside the scope restarts at the scope's first word.
        model.selectTokens(try word("Hallo", in: model)...(try word("Hallo", in: model)))
        model.moveSelection(by: 1, within: second)
        #expect(selected(model) == "Dag")
    }

    @Test func selectTokensTrimsToWordsAndTranslates() async throws {
        let model = makeModel("Hallo, wereld.")
        let page = try #require(model.page)
        model.selectTokens(0...(page.tokens.count - 1))      // includes the trailing "."
        #expect(selected(model) == "Hallo, wereld")
        await model.translationTask?.value
        #expect(model.card?.translation == "EN(Hallo, wereld)")
    }

    @Test func selectTokensWithoutWordsIsIgnored() throws {
        let model = makeModel("Hallo, wereld.")
        let page = try #require(model.page)
        let comma = try #require(page.tokens.firstIndex { $0.text == "," })
        model.selectTokens(comma...comma)
        #expect(model.selection?.selection == nil)
        #expect(model.card == nil)
    }

    // MARK: - VoiceOver paragraphs

    @Test func paragraphLabelIsItsText() throws {
        let model = makeModel("Hallo, wereld.\n\nDag vriend.")
        let page = try #require(model.page)
        #expect(ReaderAccessibility.label(of: page, tokenIndices: page.paragraphs[0]) == "Hallo, wereld")
        #expect(ReaderAccessibility.label(of: page, tokenIndices: page.paragraphs[1]) == "Dag vriend")
    }

    @Test func sentencesSplitAParagraph() throws {
        let model = makeModel("De hond rent. De kat slaapt. En jij?")
        let page = try #require(model.page)
        let sentences = ReaderAccessibility.sentences(of: page, tokenIndices: page.paragraphs[0])
        #expect(sentences.map(page.text(for:)) == ["De hond rent", "De kat slaapt", "En jij"])
    }

    @Test func sentenceContainingSelection() throws {
        let model = makeModel("De hond rent. De kat slaapt.")
        let page = try #require(model.page)
        let sentences = ReaderAccessibility.sentences(of: page, tokenIndices: page.paragraphs[0])
        let kat = try word("kat", in: model)
        #expect(ReaderAccessibility.sentence(containing: kat...kat, in: sentences) == sentences[1])
        #expect(ReaderAccessibility.sentence(containing: nil, in: sentences) == sentences[0])
    }

    @Test func abbreviationsDoNotSplitSentences() throws {
        let model = makeModel("Hij woont in de Kerkstraat nr. 12 in Utrecht. Zij woont ernaast.")
        let page = try #require(model.page)
        let sentences = ReaderAccessibility.sentences(of: page, tokenIndices: page.paragraphs[0])
        #expect(sentences.count == 2, "\(sentences.map(page.text(for:)))")
    }

    @Test func valueShowsSelectionAndTranslationOnlyInItsParagraph() throws {
        let model = makeModel("Hallo wereld.\n\nDag vriend.")
        let page = try #require(model.page)
        let hallo = try word("Hallo", in: model)
        let first = page.paragraphs[0], second = page.paragraphs[1]
        #expect(ReaderAccessibility.value(selection: hallo...hallo, tokenIndices: first,
                                          source: "Hallo", translation: "Hello") == "Hallo: Hello")
        #expect(ReaderAccessibility.value(selection: hallo...hallo, tokenIndices: first,
                                          source: "Hallo", translation: nil) == "Hallo")
        #expect(ReaderAccessibility.value(selection: hallo...hallo, tokenIndices: second,
                                          source: "Hallo", translation: "Hello") == "")
        #expect(ReaderAccessibility.value(selection: nil, tokenIndices: first,
                                          source: nil, translation: nil) == "")
    }

    // MARK: - Photo panel

    @Test(arguments: [
        (true, true, true, true),
        (false, true, true, false),     // iPhone: always the sheet
        (true, false, true, false),     // no photo on this page
        (true, true, false, false),     // panel turned off
    ])
    func photoPanelRule(isWide: Bool, hasPhoto: Bool, enabled: Bool, expected: Bool) {
        #expect(ReaderLayout.showsPhotoPanel(isWide: isWide, hasPhoto: hasPhoto, panelEnabled: enabled) == expected)
    }

    @Test func zoomIsClamped() {
        #expect(ReaderLayout.clampZoom(0.3) == 1)
        #expect(ReaderLayout.clampZoom(2.5) == 2.5)
        #expect(ReaderLayout.clampZoom(9) == 4)
    }
}
