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
        let story = Story(title: "Cuento", language: .spanish)
        context.insert(story)
        for text in texts { story.appendPage(text: text, imageData: nil) }
        return story
    }

    private func texts(_ story: Story) -> [String] { story.sortedPages.map(\.text) }
    private func indexes(_ story: Story) -> [Int] { story.sortedPages.map(\.index) }

    @Test func moveLastPageToFront() {
        let story = makeStory(["uno", "dos", "tres"])
        story.movePages(fromOffsets: [2], toOffset: 0)
        #expect(texts(story) == ["tres", "uno", "dos"])
        #expect(indexes(story) == [0, 1, 2])
    }

    @Test func moveFirstPageToEnd() {
        let story = makeStory(["uno", "dos", "tres"])
        story.movePages(fromOffsets: [0], toOffset: 3)
        #expect(texts(story) == ["dos", "tres", "uno"])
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
        let story = makeStory(["uno", "dos", "tres"])
        story.deletePage(story.sortedPages[1])
        try context.save()
        #expect(texts(story) == ["uno", "tres"])
        #expect(indexes(story) == [0, 1])
        #expect(try context.fetchCount(FetchDescriptor<StoryPage>()) == 2, "The page must be deleted, not orphaned")
    }

    @Test func deleteFirstPageReindexes() {
        let story = makeStory(["uno", "dos", "tres"])
        story.deletePage(story.sortedPages[0])
        #expect(texts(story) == ["dos", "tres"])
        #expect(indexes(story) == [0, 1])
    }

    @Test func appendAfterDeleteContinuesNumbering() {
        let story = makeStory(["uno", "dos", "tres"])
        story.deletePage(story.sortedPages[2])
        story.appendPage(text: "cuatro", imageData: nil)
        #expect(texts(story) == ["uno", "dos", "cuatro"])
        #expect(indexes(story) == [0, 1, 2])
    }

    @Test func updateTextTrimsWhitespace() {
        let story = makeStory(["Hola mundo"])
        let page = story.sortedPages[0]
        story.updateText(of: page, to: "  Hola, mundo.\n\nSegundo párrafo.\n ")
        #expect(page.text == "Hola, mundo.\n\nSegundo párrafo.")
        #expect(page.paragraphs == ["Hola, mundo.", "Segundo párrafo."])
    }

    @Test func updateTextIgnoresPagesOfOtherStories() {
        let story = makeStory(["uno"])
        let other = makeStory(["otro"])
        story.updateText(of: other.sortedPages[0], to: "cambiado")
        #expect(other.sortedPages[0].text == "otro")
    }

    @Test func readerFollowsEditedText() {
        let story = makeStory(["Texto con un error de OCR."])
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        story.updateText(of: story.sortedPages[0], to: "Texto corregido.")
        model.rebuildPage()
        let words = model.page.map { page in page.wordIndices.map { page.tokens[$0].text } }
        #expect(words == ["Texto", "corregido"])
    }
}
