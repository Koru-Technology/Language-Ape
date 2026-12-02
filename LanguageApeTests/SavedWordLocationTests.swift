import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Linking a study-list word back to where it was saved.
struct SavedWordLocationTests {
    nonisolated static let pages: [[String]] = [
        ["Elke zaterdag gaat Sanne naar de markt.", "Ze kopen brood en kaas."],
        ["Op zondag fietsen ze naar het strand.", "Het waait hard,\nmaar de zon schijnt."],
    ]

    // MARK: - Pure lookup

    @Test func storedLocationWins() {
        let location = SavedWordLocation.locate(pageIndex: 1, paragraphIndex: 1, context: "Ze kopen brood en kaas.",
                                                term: "brood", pages: Self.pages)
        #expect(location == StoryLocation(pageIndex: 1, paragraphIndex: 1))
    }

    @Test func storedParagraphOutOfRangeFallsBackToPageStart() {
        let location = SavedWordLocation.locate(pageIndex: 1, paragraphIndex: 9, context: "", term: "x", pages: Self.pages)
        #expect(location == StoryLocation(pageIndex: 1, paragraphIndex: 0))
    }

    @Test func missingPageSearchesForTheContext() {
        // Page 5 was deleted since the word was saved.
        let location = SavedWordLocation.locate(pageIndex: 5, paragraphIndex: 0, context: "Ze kopen brood en kaas.",
                                                term: "brood", pages: Self.pages)
        #expect(location == StoryLocation(pageIndex: 0, paragraphIndex: 1))
    }

    @Test func oldWordsAreFoundByContextIgnoringCaseAndWhitespace() {
        let location = SavedWordLocation.locate(pageIndex: nil, paragraphIndex: nil,
                                                context: "het waait HARD, maar de zon schijnt.",
                                                term: "waait", pages: Self.pages)
        #expect(location == StoryLocation(pageIndex: 1, paragraphIndex: 1))
    }

    @Test func fallsBackToTheTermThenTheStart() {
        let byTerm = SavedWordLocation.locate(pageIndex: nil, paragraphIndex: nil, context: "Edited away.",
                                              term: "strand", pages: Self.pages)
        #expect(byTerm == StoryLocation(pageIndex: 1, paragraphIndex: 0))
        let nowhere = SavedWordLocation.locate(pageIndex: nil, paragraphIndex: nil, context: "Gone.",
                                               term: "fiets", pages: [])
        #expect(nowhere == .start)
    }

    @Test func locatesAgainstTheReadersCleanedParagraphs() throws {
        let container = try ModelContainer.languageApe(inMemory: true)
        let story = Story(title: "De markt")
        container.mainContext.insert(story)
        // The reader drops the title heading, so "Ze kopen brood." is reader paragraph 0.
        story.appendPage(text: "De markt\n\nZe kopen brood.", imageData: nil)
        let word = SavedWord(term: "brood", translation: "bread", context: "Ze kopen brood.", storyID: story.id)
        #expect(SavedWordLocation.locate(word, in: story) == StoryLocation(pageIndex: 0, paragraphIndex: 0))
    }

    // MARK: - Saving

    @Test func upsertStoresAndUpdatesTheLocation() throws {
        let container = try ModelContainer.languageApe(inMemory: true)
        let context = container.mainContext
        let word = SavedWord.upsert(term: "kaas", translation: "cheese", context: "Ze kopen kaas.", storyID: nil,
                                    pageIndex: 1, paragraphIndex: 2, in: context)
        #expect(word.pageIndex == 1)
        #expect(word.paragraphIndex == 2)
        // Saving again elsewhere moves it; saving without a location keeps the old one.
        SavedWord.upsert(term: "kaas", translation: "cheese", context: "Kaas!", storyID: nil,
                         pageIndex: 0, paragraphIndex: 0, in: context)
        #expect(word.pageIndex == 0)
        SavedWord.upsert(term: "kaas", translation: "cheese", context: "Kaas.", storyID: nil, in: context)
        #expect(word.pageIndex == 0)
        #expect(try context.fetch(FetchDescriptor<SavedWord>()).count == 1)
    }

    @Test func newWordsHaveNoLocationByDefault() {
        let word = SavedWord(term: "x", translation: "x", context: "", storyID: nil)
        #expect(word.pageIndex == nil)
        #expect(word.paragraphIndex == nil)
    }

    @Test func readerRecordsPageAndParagraphWhenSaving() async throws {
        let container = try ModelContainer.languageApe(inMemory: true)
        let context = container.mainContext
        let story = Story(title: "Twee")
        context.insert(story)
        story.appendPage(text: "Eerste pagina.", imageData: nil)
        story.appendPage(text: "Een alinea.\n\nDe tweede alinea met kaas.", imageData: nil)

        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.pageIndex = 1
        model.rebuildPage()
        let page = try #require(model.page)
        let kaas = try #require(page.tokens.indices.first { page.tokens[$0].text == "kaas" })
        model.selectTokens(kaas...kaas)
        await model.translationTask?.value
        let card = try #require(model.card)
        #expect(model.selectedParagraph == 1)

        model.toggleSave(card, in: context)
        let saved = try #require(try context.fetch(FetchDescriptor<SavedWord>()).first)
        #expect(saved.pageIndex == 1)
        #expect(saved.paragraphIndex == 1)
        #expect(SavedWordLocation.locate(saved, in: story) == StoryLocation(pageIndex: 1, paragraphIndex: 1))
    }

    // MARK: - Opening

    @Test func openStoryCarriesTheLocation() {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let id = UUID()
        state.openStory(id: id, at: StoryLocation(pageIndex: 2, paragraphIndex: 3))
        #expect(state.pendingStoryID == id)
        #expect(state.pendingStoryLocation == StoryLocation(pageIndex: 2, paragraphIndex: 3))
        state.openStory(id: id)
        #expect(state.pendingStoryLocation == nil, "Without a location the reader resumes where it was")
    }
}
