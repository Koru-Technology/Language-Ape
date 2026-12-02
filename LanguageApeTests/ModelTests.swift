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
        let story = Story(title: "Cuento", language: .spanish)
        context.insert(story)
        story.appendPage(text: "Uno", imageData: nil)
        story.appendPage(text: "Dos", imageData: Data([1, 2, 3]))
        story.appendPage(text: "Tres", imageData: nil)
        try context.save()

        #expect(story.sortedPages.map(\.index) == [0, 1, 2])
        #expect(story.sortedPages.map(\.text) == ["Uno", "Dos", "Tres"])
        #expect(story.sortedPages[1].imageData == Data([1, 2, 3]))
        #expect(story.sortedPages.allSatisfy { $0.story === story })
    }

    @Test func appendPageContinuesAfterHighestIndex() throws {
        let story = Story(title: "Cuento", language: .spanish,
                          pages: [StoryPage(index: 5, text: "Cinco"), StoryPage(index: 2, text: "Dos")])
        context.insert(story)
        story.appendPage(text: "Seis", imageData: nil)
        #expect(story.sortedPages.map(\.index) == [2, 5, 6])
        #expect(story.sortedPages.last?.text == "Seis")
    }

    @Test func languageRoundTripsAndFallsBackToSpanish() {
        #expect(Story(title: "A", language: .dutch).language == .dutch)
        #expect(Story(title: "A", language: .japanese).languageCode == "ja")
        let broken = Story(title: "B", language: .dutch)
        broken.languageCode = "xx"
        #expect(broken.language == .spanish)
    }

    @Test func previewUsesFirstPageWithoutNewlines() {
        let story = Story(title: "Cuento", language: .spanish)
        context.insert(story)
        #expect(story.preview == "")
        story.appendPage(text: "Primera línea\n\nSegundo párrafo", imageData: nil)
        story.appendPage(text: "Otra página", imageData: nil)
        #expect(story.preview == "Primera línea  Segundo párrafo")
        #expect(!story.preview.contains("\n"))
    }

    @Test func previewIsCappedAt140Characters() {
        let story = Story(title: "Cuento", language: .spanish)
        context.insert(story)
        story.appendPage(text: String(repeating: "a", count: 500), imageData: nil)
        #expect(story.preview.count == 140)
    }

    @Test func deletingStoryDeletesItsPages() throws {
        let story = Story(title: "Cuento", language: .spanish)
        context.insert(story)
        story.appendPage(text: "Uno", imageData: nil)
        story.appendPage(text: "Dos", imageData: nil)
        let other = Story(title: "Otro", language: .spanish)
        context.insert(other)
        other.appendPage(text: "Tres", imageData: nil)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<StoryPage>()) == 3)

        context.delete(story)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Story>()) == 1)
        let remaining = try context.fetch(FetchDescriptor<StoryPage>())
        #expect(remaining.map(\.text) == ["Tres"])
    }

    @Test func pageParagraphsSplitOnBlankLinesAndTrim() {
        let page = StoryPage(index: 0, text: "  Uno \n\n\n\nDos\nsigue\n\n   \n\n Tres  ")
        #expect(page.paragraphs == ["Uno", "Dos\nsigue", "Tres"])
        #expect(StoryPage(index: 0, text: "").paragraphs.isEmpty)
    }

    // MARK: - SavedWord keys

    @Test func keyIgnoresCaseWhitespaceAndPunctuation() {
        let key = SavedWord.makeKey(term: "Mercado", language: .spanish)
        #expect(key == "es:mercado")
        #expect(SavedWord.makeKey(term: "  mercado. ", language: .spanish) == key)
        #expect(SavedWord.makeKey(term: "¡MERCADO!", language: .spanish) == key)
        #expect(SavedWord.makeKey(term: "mercado", language: .dutch) == "nl:mercado")
    }

    @Test func normalizeKeepsInnerPunctuationAndSpaces() {
        #expect(SavedWord.normalize("  Buenos días, ") == "buenos días")
        #expect(SavedWord.normalize("\"El café\"") == "el café")
        #expect(SavedWord.normalize("¿Qué tal?") == "qué tal")
    }

    // MARK: - SavedWord.upsert

    @Test func upsertInsertsThenUpdates() throws {
        let storyA = UUID()
        SavedWord.upsert(term: "mercado", translation: "market", language: .spanish,
                         context: "Va al mercado.", storyID: storyA, in: context)
        try context.save()
        let updated = SavedWord.upsert(term: "Mercado", translation: "marketplace", language: .spanish,
                                       context: "El mercado abre.", storyID: nil, in: context)
        try context.save()

        let words = try context.fetch(FetchDescriptor<SavedWord>())
        #expect(words.count == 1)
        #expect(words.first === updated)
        #expect(updated.translation == "marketplace")
        #expect(updated.context == "El mercado abre.")
        #expect(updated.storyID == storyA, "A nil storyID keeps the existing one")
        #expect(updated.term == "mercado", "The term keeps its original spelling")
    }

    @Test func upsertReplacesStoryIDWhenGiven() throws {
        let storyA = UUID(), storyB = UUID()
        SavedWord.upsert(term: "pan", translation: "bread", language: .spanish,
                         context: "", storyID: storyA, in: context)
        try context.save()
        let word = SavedWord.upsert(term: "pan", translation: "bread", language: .spanish,
                                    context: "", storyID: storyB, in: context)
        #expect(word.storyID == storyB)
    }

    @Test func upsertKeepsLanguagesSeparate() throws {
        SavedWord.upsert(term: "is", translation: "is", language: .dutch, context: "", storyID: nil, in: context)
        try context.save()
        SavedWord.upsert(term: "is", translation: "-", language: .spanish, context: "", storyID: nil, in: context)
        try context.save()

        let words = try context.fetch(FetchDescriptor<SavedWord>(sortBy: [SortDescriptor(\.languageCode)]))
        #expect(words.map(\.languageCode) == ["es", "nl"])
        #expect(words.map(\.key) == ["es:is", "nl:is"])
    }

    @Test func newSavedWordStoresAllFields() {
        let story = UUID()
        let word = SavedWord.upsert(term: "zee", translation: "sea", language: .dutch,
                                    context: "Een dag aan zee.", storyID: story, in: context)
        #expect(word.term == "zee")
        #expect(word.translation == "sea")
        #expect(word.languageCode == "nl")
        #expect(word.context == "Een dag aan zee.")
        #expect(word.storyID == story)
        #expect(word.key == "nl:zee")
    }
}
