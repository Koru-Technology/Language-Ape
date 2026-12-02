import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// `Story`'s page-editing rules: reorder, delete and edit keep indexes 0…n-1.
struct PageEditingTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
    }

    private func makeStory(_ texts: [String]) -> Story {
        let story = Story(title: "Verhaal")
        context.insert(story)
        for text in texts { story.appendPage(text: text, imageData: nil) }
        return story
    }

    private func texts(_ story: Story) -> [String] { story.sortedPages.map(\.text) }
    private func indexes(_ story: Story) -> [Int] { story.sortedPages.map(\.index) }

    @Test func moveLastPageToFront() {
        let story = makeStory(["een", "twee", "drie"])
        story.movePages(fromOffsets: [2], toOffset: 0)
        #expect(texts(story) == ["drie", "een", "twee"])
        #expect(indexes(story) == [0, 1, 2])
    }

    @Test func moveFirstPageToEnd() {
        let story = makeStory(["een", "twee", "drie"])
        story.movePages(fromOffsets: [0], toOffset: 3)
        #expect(texts(story) == ["twee", "drie", "een"])
        #expect(indexes(story) == [0, 1, 2])
    }

    @Test func moveSeveralPages() {
        let story = makeStory(["a", "b", "c", "d"])
        story.movePages(fromOffsets: [0, 2], toOffset: 4)
        #expect(texts(story) == ["b", "d", "a", "c"])
        #expect(indexes(story) == [0, 1, 2, 3])
    }

    @Test func moveNormalizesGappyIndexes() {
        let story = makeStory(["a", "b"])
        story.sortedPages[1].index = 7
        story.movePages(fromOffsets: [0], toOffset: 0)   // no-op move still reindexes
        #expect(indexes(story) == [0, 1])
    }

    @Test func deleteMiddlePageReindexes() throws {
        let story = makeStory(["een", "twee", "drie"])
        story.deletePage(story.sortedPages[1])
        try context.save()
        #expect(texts(story) == ["een", "drie"])
        #expect(indexes(story) == [0, 1])
        #expect(try context.fetchCount(FetchDescriptor<StoryPage>()) == 2, "The page must be deleted, not orphaned")
    }

    @Test func deleteFirstPageReindexes() {
        let story = makeStory(["een", "twee", "drie"])
        story.deletePage(story.sortedPages[0])
        #expect(texts(story) == ["twee", "drie"])
        #expect(indexes(story) == [0, 1])
    }

    @Test func appendAfterDeleteContinuesNumbering() {
        let story = makeStory(["een", "twee", "drie"])
        story.deletePage(story.sortedPages[2])
        story.appendPage(text: "vier", imageData: nil)
        #expect(texts(story) == ["een", "twee", "vier"])
        #expect(indexes(story) == [0, 1, 2])
    }

    @Test func updateTextTrimsWhitespace() {
        let story = makeStory(["Hallo wereld"])
        let page = story.sortedPages[0]
        story.updateText(of: page, to: "  Hallo, wereld.\n\nTweede alinea.\n ")
        #expect(page.text == "Hallo, wereld.\n\nTweede alinea.")
        #expect(page.paragraphs == ["Hallo, wereld.", "Tweede alinea."])
    }

    @Test func updateTextIgnoresPagesOfOtherStories() {
        let story = makeStory(["een"])
        let other = makeStory(["ander"])
        story.updateText(of: other.sortedPages[0], to: "gewijzigd")
        #expect(other.sortedPages[0].text == "ander")
    }

    @Test func readerFollowsEditedText() {
        let story = makeStory(["Tekst met een OCR-fout."])
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        story.updateText(of: story.sortedPages[0], to: "Verbeterde tekst.")
        model.rebuildPage()
        let words = model.page.map { page in page.wordIndices.map { page.tokens[$0].text } }
        #expect(words == ["Verbeterde", "tekst"])
    }
}
