import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Edit Line (reader's … menu): replace the selected text on the page.
struct PopoverEditTests {
    let container: ModelContainer
    init() throws { container = try ModelContainer.languageApe(inMemory: true) }

    private func model(_ text: String, title: String = "Test") -> ReaderModel {
        let story = Story(title: title)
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

    private func select(from first: String, to last: String, in model: ReaderModel) async throws {
        let page = try #require(model.page)
        let start = try #require(page.tokens.firstIndex { $0.isWord && $0.text == first })
        let end = try #require(page.tokens.lastIndex { $0.isWord && $0.text == last })
        model.selectTokens(start...end)
        await model.translationTask?.value
    }

    private func storedText(_ model: ReaderModel) -> String? { model.story.sortedPages.first?.text }

    @Test func doneReplacesTheSelectionOnThePage() async throws {
        let model = model("Hij liep naar de rnolen.\n\nDaarna ging hij naar huis.")
        try await select("rnolen", in: model)
        model.beginEditingLine()
        #expect(model.card?.editingText == "rnolen")

        model.replaceSelection(with: "  molen ")
        #expect(storedText(model) == "Hij liep naar de molen.\n\nDaarna ging hij naar huis.")
        #expect(model.page?.text == "Hij liep naar de molen.\n\nDaarna ging hij naar huis.")
        #expect(model.card == nil, "No popover after editing")
        #expect(model.selection?.selection == nil)
    }

    @Test func replacesAPhrase() async throws {
        let model = model("Ze kopen kaas op de markt.")
        try await select(from: "kopen", to: "op", in: model)
        model.beginEditingLine()
        #expect(model.card?.editingText == "kopen kaas op")
        model.replaceSelection(with: "verkopen brood op")
        #expect(storedText(model) == "Ze verkopen brood op de markt.")
    }

    @Test func aSelectionAcrossParagraphsJoinsThem() async throws {
        let model = model("Eerste alinea hier.\n\nTweede alinea daar.")
        try await select(from: "hier", to: "Tweede", in: model)
        model.beginEditingLine()
        model.replaceSelection(with: "hier, en de tweede")
        #expect(storedText(model) == "Eerste alinea hier, en de tweede alinea daar.")
    }

    @Test func keepsWhatTheReaderHides() async throws {
        // The title heading and page number are hidden by PageCleaner but stay stored; line breaks in
        // other paragraphs stay too.
        let model = model("De Markt\n\nOp zaterdag is er\neen markt.\n\nZe kopen kaas.\n\n12", title: "De Markt")
        #expect(model.page?.text == "Op zaterdag is er een markt.\n\nZe kopen kaas.")
        try await select("kaas", in: model)
        model.beginEditingLine()
        model.replaceSelection(with: "brood")
        #expect(storedText(model) == "De Markt\n\nOp zaterdag is er\neen markt.\n\nZe kopen brood.\n\n12")
    }

    @Test func editingAParagraphWithLineBreaksJoinsItsLines() async throws {
        let model = model("Op zaterdag is er\neen markt.")
        try await select("markt", in: model)
        model.beginEditingLine()
        model.replaceSelection(with: "braderie")
        #expect(storedText(model) == "Op zaterdag is er een braderie.")
    }

    @Test func anUnchangedEditChangesNothing() async throws {
        let model = model("Hij liep naar de molen.")
        try await select("molen", in: model)
        model.beginEditingLine()
        model.replaceSelection(with: "molen")
        #expect(storedText(model) == "Hij liep naar de molen.")
        #expect(model.card?.isEditing == false)
        #expect(model.card?.source == "molen", "Cancelling keeps the selection and its popover")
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
        #expect(storedText(model) == "Hij liep naar de molen.")
    }

    @Test func pageTextEditMapsTheSelectionBack() throws {
        let display = "Twee.\n\nDrie vier."
        let range = try #require(display.range(of: "vier"))
        #expect(PageTextEdit.replacing(range, in: display, with: "vijf",
                                       storedText: "1\n\nTwee.\n\nDrie\nvier.")
                == "1\n\nTwee.\n\nDrie vijf.")
        // Text the reader shows that isn't in the stored page can't be mapped.
        #expect(PageTextEdit.replacing(range, in: display, with: "vijf", storedText: "Iets anders.") == nil)
    }
}
