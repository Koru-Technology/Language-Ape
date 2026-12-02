import Foundation
import SwiftData
import Testing
@testable import LanguageApe

struct ModelTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
    }

    // MARK: - Story and StoryPage

    @Test func appendPageAssignsIncreasingIndexes() throws {
        let story = Story(title: "Verhaal")
        context.insert(story)
        story.appendPage(text: "Een", imageData: nil)
        story.appendPage(text: "Twee", imageData: Data([1, 2, 3]))
        story.appendPage(text: "Drie", imageData: nil)
        try context.save()

        #expect(story.sortedPages.map(\.index) == [0, 1, 2])
        #expect(story.sortedPages.map(\.text) == ["Een", "Twee", "Drie"])
        #expect(story.sortedPages[1].imageData == Data([1, 2, 3]))
        #expect(story.sortedPages.allSatisfy { $0.story === story })
    }

    @Test func appendPageContinuesAfterHighestIndex() throws {
        let story = Story(title: "Verhaal",
                          pages: [StoryPage(index: 5, text: "Vijf"), StoryPage(index: 2, text: "Twee")])
        context.insert(story)
        story.appendPage(text: "Zes", imageData: nil)
        #expect(story.sortedPages.map(\.index) == [2, 5, 6])
        #expect(story.sortedPages.last?.text == "Zes")
    }

    @Test func newStoriesAreDutch() {
        #expect(Story(title: "A").languageCode == Dutch.code)
        #expect(SavedWord(term: "a", translation: "a", context: "", storyID: nil).languageCode == Dutch.code)
    }

    @Test func previewUsesFirstPageWithoutNewlines() {
        let story = Story(title: "Verhaal")
        context.insert(story)
        #expect(story.preview == "")
        story.appendPage(text: "Eerste regel\n\nTweede alinea", imageData: nil)
        story.appendPage(text: "Andere pagina", imageData: nil)
        #expect(story.preview == "Eerste regel  Tweede alinea")
        #expect(!story.preview.contains("\n"))
    }

    @Test func previewIsCappedAt140Characters() {
        let story = Story(title: "Verhaal")
        context.insert(story)
        story.appendPage(text: String(repeating: "a", count: 500), imageData: nil)
        #expect(story.preview.count == 140)
    }

    @Test func deletingStoryDeletesItsPages() throws {
        let story = Story(title: "Verhaal")
        context.insert(story)
        story.appendPage(text: "Een", imageData: nil)
        story.appendPage(text: "Twee", imageData: nil)
        let other = Story(title: "Ander")
        context.insert(other)
        other.appendPage(text: "Drie", imageData: nil)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<StoryPage>()) == 3)

        context.delete(story)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Story>()) == 1)
        let remaining = try context.fetch(FetchDescriptor<StoryPage>())
        #expect(remaining.map(\.text) == ["Drie"])
    }

    @Test func pageParagraphsSplitOnBlankLinesAndTrim() {
        let page = StoryPage(index: 0, text: "  Een \n\n\n\nTwee\ngaat door\n\n   \n\n Drie  ")
        #expect(page.paragraphs == ["Een", "Twee\ngaat door", "Drie"])
        #expect(StoryPage(index: 0, text: "").paragraphs.isEmpty)
    }

    // MARK: - SavedWord keys

    @Test func keyIgnoresCaseWhitespaceAndPunctuation() {
        let key = SavedWord.makeKey(term: "Markt")
        #expect(key == "nl:markt")
        #expect(SavedWord.makeKey(term: "  markt. ") == key)
        #expect(SavedWord.makeKey(term: "\"MARKT!\"") == key)
    }

    @Test func normalizeKeepsInnerPunctuationAndSpaces() {
        #expect(SavedWord.normalize("  Goedemorgen, ") == "goedemorgen")
        #expect(SavedWord.normalize("\"Het café\"") == "het café")
        #expect(SavedWord.normalize("Hoe gaat het?") == "hoe gaat het")
        #expect(SavedWord.normalize("'s avonds") == "s avonds")
    }

    // MARK: - SavedWord.upsert

    @Test func upsertInsertsThenUpdates() throws {
        let storyA = UUID()
        SavedWord.upsert(term: "markt", translation: "market", context: "Ze gaat naar de markt.",
                         storyID: storyA, in: context)
        try context.save()
        let updated = SavedWord.upsert(term: "Markt", translation: "marketplace",
                                       context: "De markt gaat open.", storyID: nil, in: context)
        try context.save()

        let words = try context.fetch(FetchDescriptor<SavedWord>())
        #expect(words.count == 1)
        #expect(words.first === updated)
        #expect(updated.translation == "marketplace")
        #expect(updated.context == "De markt gaat open.")
        #expect(updated.storyID == storyA, "A nil storyID keeps the existing one")
        #expect(updated.term == "markt", "The term keeps its original spelling")
    }

    @Test func upsertReplacesStoryIDWhenGiven() throws {
        let storyA = UUID(), storyB = UUID()
        SavedWord.upsert(term: "brood", translation: "bread", context: "", storyID: storyA, in: context)
        try context.save()
        let word = SavedWord.upsert(term: "brood", translation: "bread", context: "", storyID: storyB, in: context)
        #expect(word.storyID == storyB)
    }

    /// Libraries from when the app had several languages may hold other languages' words.
    /// Saving the same spelling in Dutch must not overwrite them.
    @Test func upsertIgnoresLegacyNonDutchWords() throws {
        let legacy = SavedWord(term: "is", translation: "-", context: "", storyID: nil)
        legacy.languageCode = "es"
        legacy.key = "es:is"
        context.insert(legacy)
        try context.save()
        SavedWord.upsert(term: "is", translation: "is", context: "", storyID: nil, in: context)
        try context.save()

        let words = try context.fetch(FetchDescriptor<SavedWord>(sortBy: [SortDescriptor(\.languageCode)]))
        #expect(words.map(\.languageCode) == ["es", "nl"])
        #expect(words.map(\.key) == ["es:is", "nl:is"])
        #expect(legacy.translation == "-")
    }

    @Test func newSavedWordStoresAllFields() {
        let story = UUID()
        let word = SavedWord.upsert(term: "zee", translation: "sea",
                                    context: "Een dag aan zee.", storyID: story, in: context)
        #expect(word.term == "zee")
        #expect(word.translation == "sea")
        #expect(word.languageCode == "nl")
        #expect(word.context == "Een dag aan zee.")
        #expect(word.storyID == story)
        #expect(word.key == "nl:zee")
    }
}
