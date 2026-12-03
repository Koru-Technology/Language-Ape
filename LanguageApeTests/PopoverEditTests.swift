import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Edit Line: translate and save an edited word or phrase instead of the selection.
struct PopoverEditTests {
    let container: ModelContainer
    init() throws { container = try ModelContainer.languageApe(inMemory: true) }

    private func model(_ text: String) -> ReaderModel {
        let story = Story(title: "Test")
        container.mainContext.insert(story)
        story.appendPage(text: text, imageData: nil)
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        return model
    }

    private func select(_ word: String, in model: ReaderModel) async throws {
        let page = try #require(model.page)
        let index = try #require(page.tokens.firstIndex { $0.isWord && $0.text == word })
        model.selectTokens(index...index)
        await model.translationTask?.value
    }

    @Test func editTranslatesTheEditedText() async throws {
        let model = model("Hij liep naar de molen.")
        try await select("liep", in: model)
        #expect(model.card?.source == "liep")

        model.editSource("  lopen ")
        await model.translationTask?.value
        #expect(model.card?.source == "lopen")
        #expect(model.card?.translation == "EN(lopen)")
        #expect(model.card?.isEdited == true)
        #expect(model.card?.context == "Hij liep naar de molen.", "The original sentence stays the context")
    }

    @Test func savingAfterEditSavesTheEditedText() async throws {
        let model = model("Hij liep naar de molen.")
        try await select("liep", in: model)
        model.editSource("lopen")
        await model.translationTask?.value
        let content = try #require(model.card)
        model.toggleSave(content, in: container.mainContext)
        let words = try container.mainContext.fetch(FetchDescriptor<SavedWord>())
        #expect(words.map(\.term) == ["lopen"])
        #expect(words.first?.translation == "EN(lopen)")
        #expect(words.first?.context == "Hij liep naar de molen.")
    }

    @Test func emptyOrUnchangedEditDoesNothing() async throws {
        let model = model("Hij liep naar de molen.")
        try await select("liep", in: model)
        model.editSource("   ")
        model.editSource("liep")
        #expect(model.card?.source == "liep")
        #expect(model.card?.isEdited == false)
    }

    @Test func newSelectionAfterEditIsNotEdited() async throws {
        let model = model("Hij liep naar de molen.")
        try await select("liep", in: model)
        model.editSource("lopen")
        await model.translationTask?.value
        try await select("molen", in: model)
        #expect(model.card?.source == "molen")
        #expect(model.card?.isEdited == false)
    }

    @Test func retryAfterEditKeepsTheEditedText() async throws {
        let model = model("Hij liep naar de molen.")
        try await select("liep", in: model)
        model.editSource("lopen")
        await model.translationTask?.value
        model.retryTranslation()
        await model.translationTask?.value
        #expect(model.card?.source == "lopen")
    }

    @Test func typedWordGetsItsLexiconEntry() {
        let huis = LexiconEntry(id: 1, lemma: "huis", pos: .noun, articles: [.het], plural: "huizen",
                                gloss: "house", wiktionaryTitle: "huis")
        let builder = WordInsightBuilder(lexicon: InMemoryLexicon(entries: [huis],
                                                                  forms: [(form: "huizen", entryID: 1, features: "plural")]))
        let insight = builder.insight(forTyped: "huizen")
        #expect(insight.isTyped)
        #expect(insight.entry?.lemma == "huis")
        #expect(insight.articles == [.het])
        let phrase = builder.insight(forTyped: "het huis")
        #expect(phrase.isTyped)
        #expect(phrase.entry == nil)
    }

    @Test func editLineNeedsASelection() async throws {
        let model = model("Hij liep naar de molen.")
        #expect(!model.canEditLine)
        model.beginEditingLine()
        #expect(model.card == nil)

        try await select("liep", in: model)
        #expect(model.canEditLine)
        model.beginEditingLine()
        #expect(model.card?.isEditing == true)
        model.cancelEditingLine()
        #expect(model.card?.isEditing == false)
        #expect(model.card?.source == "liep")
    }

    @Test func confirmingAnEditClosesTheEditor() async throws {
        let model = model("Hij liep naar de molen.")
        try await select("liep", in: model)
        model.beginEditingLine()
        model.editSource("lopen")
        await model.translationTask?.value
        #expect(model.card?.isEditing == false)
        #expect(model.card?.source == "lopen")
    }
}
