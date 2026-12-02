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

    private func makeModel(_ text: String, language: StudyLanguage = .spanish,
                           translator: FakeTranslator = FakeTranslator()) -> ReaderModel {
        let story = Story(title: "Cuento", language: language)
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
        let model = makeModel("Hola mundo bonito.")
        model.moveSelection(by: 1)
        #expect(selected(model) == "Hola")
        await model.translationTask?.value
        #expect(model.card?.phase == .translated("EN(Hola)"))
    }

    @Test func previousWordWithNothingSelectedSelectsTheLastWord() {
        let model = makeModel("Hola mundo bonito.")
        model.moveSelection(by: -1)
        #expect(selected(model) == "bonito")
    }

    @Test func stepsForwardAndBackSkippingPunctuationAndParagraphBreaks() {
        let model = makeModel("Hola, mundo.\n\nAdiós amigo.")
        model.moveSelection(by: 1)
        model.moveSelection(by: 1)
        #expect(selected(model) == "mundo")
        model.moveSelection(by: 1)
        #expect(selected(model) == "Adiós")
        model.moveSelection(by: -1)
        #expect(selected(model) == "mundo")
    }

    @Test func stepsStopAtThePageEdges() {
        let model = makeModel("Hola mundo.")
        model.moveSelection(by: -1)                 // last word
        model.moveSelection(by: 1)
        #expect(selected(model) == "mundo")
        model.moveSelection(by: -1)
        model.moveSelection(by: -1)
        #expect(selected(model) == "Hola")
    }

    @Test func steppingFromAPhraseUsesItsEnds() throws {
        let model = makeModel("uno dos tres cuatro cinco")
        model.selectTokens(try word("dos", in: model)...(try word("cuatro", in: model)))
        #expect(selected(model) == "dos tres cuatro")
        model.moveSelection(by: 1)
        #expect(selected(model) == "cinco")
        model.selectTokens(try word("dos", in: model)...(try word("cuatro", in: model)))
        model.moveSelection(by: -1)
        #expect(selected(model) == "uno")
    }

    @Test func steppingWithinAParagraphStaysInIt() throws {
        let model = makeModel("Hola mundo.\n\nAdiós amigo.")
        let page = try #require(model.page)
        let second = page.paragraphs[1]
        model.moveSelection(by: 1, within: second)
        #expect(selected(model) == "Adiós")
        model.moveSelection(by: 1, within: second)
        model.moveSelection(by: 1, within: second)
        #expect(selected(model) == "amigo")

        // A selection outside the scope restarts at the scope's first word.
        model.selectTokens(try word("Hola", in: model)...(try word("Hola", in: model)))
        model.moveSelection(by: 1, within: second)
        #expect(selected(model) == "Adiós")
    }

    @Test func selectTokensTrimsToWordsAndTranslates() async throws {
        let model = makeModel("Hola, mundo.")
        let page = try #require(model.page)
        model.selectTokens(0...(page.tokens.count - 1))      // includes the trailing "."
        #expect(selected(model) == "Hola, mundo")
        await model.translationTask?.value
        #expect(model.card?.translation == "EN(Hola, mundo)")
    }

    @Test func selectTokensWithoutWordsIsIgnored() throws {
        let model = makeModel("Hola, mundo.")
        let page = try #require(model.page)
        let comma = try #require(page.tokens.firstIndex { $0.text == "," })
        model.selectTokens(comma...comma)
        #expect(model.selection?.selection == nil)
        #expect(model.card == nil)
    }

    @Test func japaneseSteppingUsesTokenizedWords() {
        let model = makeModel("私は学生です。", language: .japanese)
        model.moveSelection(by: 1)
        #expect(selected(model) == "私")
        model.moveSelection(by: 1)
        #expect(selected(model) == "は")
    }

    // MARK: - VoiceOver paragraphs

    @Test func paragraphLabelIsItsText() throws {
        let model = makeModel("Hola, mundo.\n\nAdiós amigo.")
        let page = try #require(model.page)
        #expect(ReaderAccessibility.label(of: page, tokenIndices: page.paragraphs[0]) == "Hola, mundo")
        #expect(ReaderAccessibility.label(of: page, tokenIndices: page.paragraphs[1]) == "Adiós amigo")
    }

    @Test func sentencesSplitAParagraph() throws {
        let model = makeModel("El perro corre. La gata duerme. ¿Y tú?")
        let page = try #require(model.page)
        let sentences = ReaderAccessibility.sentences(of: page, tokenIndices: page.paragraphs[0])
        #expect(sentences.map(page.text(for:)) == ["El perro corre", "La gata duerme", "Y tú"])
    }

    @Test func sentenceContainingSelection() throws {
        let model = makeModel("El perro corre. La gata duerme.")
        let page = try #require(model.page)
        let sentences = ReaderAccessibility.sentences(of: page, tokenIndices: page.paragraphs[0])
        let gata = try word("gata", in: model)
        #expect(ReaderAccessibility.sentence(containing: gata...gata, in: sentences) == sentences[1])
        #expect(ReaderAccessibility.sentence(containing: nil, in: sentences) == sentences[0])
    }

    @Test func japaneseSentences() throws {
        let model = makeModel("私は学生です。毎日学校へ行きます。", language: .japanese)
        let page = try #require(model.page)
        let sentences = ReaderAccessibility.sentences(of: page, tokenIndices: page.paragraphs[0])
        #expect(sentences.count == 2)
    }

    @Test func valueShowsSelectionAndTranslationOnlyInItsParagraph() throws {
        let model = makeModel("Hola mundo.\n\nAdiós amigo.")
        let page = try #require(model.page)
        let hola = try word("Hola", in: model)
        let first = page.paragraphs[0], second = page.paragraphs[1]
        #expect(ReaderAccessibility.value(selection: hola...hola, tokenIndices: first,
                                          source: "Hola", translation: "Hello") == "Hola: Hello")
        #expect(ReaderAccessibility.value(selection: hola...hola, tokenIndices: first,
                                          source: "Hola", translation: nil) == "Hola")
        #expect(ReaderAccessibility.value(selection: hola...hola, tokenIndices: second,
                                          source: "Hola", translation: "Hello") == "")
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
