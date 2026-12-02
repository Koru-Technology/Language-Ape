import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Reading position: which page and paragraph a story reopens at, and the library's progress text.
struct ReaderPositionTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
    }

    private func makeStory(pages: [String], title: String = "Cuento") -> Story {
        let story = Story(title: title, language: .spanish)
        context.insert(story)
        for text in pages { story.appendPage(text: text, imageData: nil) }
        return story
    }

    private static let threeParagraphs = "Uno uno.\n\nDos dos.\n\nTres tres."

    @Test func newStoryOpensAtTheTopOfTheFirstPage() {
        let story = makeStory(pages: [Self.threeParagraphs, "Otra página."])
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        #expect(model.pageIndex == 0)
        #expect(model.topParagraph == nil)
    }

    @Test func pagingSavesThePage() {
        let story = makeStory(pages: ["Primera.", "Segunda.", "Tercera."])
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        model.goForward()
        model.rebuildPage()
        model.goForward()
        model.rebuildPage()
        #expect(story.lastPageIndex == 2)
        model.goBack()
        model.rebuildPage()
        #expect(story.lastPageIndex == 1)
    }

    @Test func scrollingSavesTheTopParagraph() {
        let story = makeStory(pages: [Self.threeParagraphs])
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        model.topParagraph = 2
        #expect(story.lastParagraphIndex == 2)
        model.topParagraph = nil
        #expect(story.lastParagraphIndex == 0)
    }

    @Test func reopeningRestoresPageAndParagraph() {
        let story = makeStory(pages: ["Primera.", Self.threeParagraphs])
        let first = ReaderModel(story: story, translator: FakeTranslator())
        first.rebuildPage()
        first.goForward()
        first.rebuildPage()
        first.topParagraph = 1

        let reopened = ReaderModel(story: story, translator: FakeTranslator())
        reopened.rebuildPage()
        #expect(reopened.pageIndex == 1)
        #expect(reopened.topParagraph == 1)
        #expect(reopened.currentPage?.text == Self.threeParagraphs)
    }

    @Test func changingPageStartsAtTheTop() {
        let story = makeStory(pages: [Self.threeParagraphs, Self.threeParagraphs])
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        model.topParagraph = 2
        model.goForward()
        model.rebuildPage()
        #expect(model.topParagraph == nil)
        #expect(story.lastPageIndex == 1)
        #expect(story.lastParagraphIndex == 0)
    }

    @Test func editingTheTextKeepsThePositionClamped() {
        let story = makeStory(pages: [Self.threeParagraphs])
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        model.topParagraph = 1
        model.rebuildPage()               // same page, same text
        #expect(model.topParagraph == 1)

        story.sortedPages[0].text = "Solo uno."
        model.topParagraph = 2
        model.rebuildPage()               // the page now has one paragraph
        #expect(model.topParagraph == 0)
    }

    @Test func savedPositionPastTheEndIsClamped() {
        let story = makeStory(pages: ["Primera.", "Segunda."])
        story.lastPageIndex = 7
        story.lastParagraphIndex = 9
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        #expect(model.pageIndex == 1)
        #expect(model.topParagraph == nil)
        #expect(story.resumePageIndex == 1)
    }

    @Test func readingProgressText() {
        let story = makeStory(pages: ["Uno.", "Dos.", "Tres."])
        #expect(story.readingProgress == "Page 1 of 3")
        story.lastPageIndex = 2
        #expect(story.readingProgress == "Page 3 of 3")
        story.lastPageIndex = 10
        #expect(story.readingProgress == "Page 3 of 3")
    }

    @Test func continueReadingIsTheMostRecentlyOpenedStoryWithPages() {
        let never = makeStory(pages: ["Uno."], title: "Nunca")
        let older = makeStory(pages: ["Uno."], title: "Antigua")
        let newer = makeStory(pages: ["Uno."], title: "Nueva")
        let empty = makeStory(pages: [], title: "Vacía")
        older.lastOpenedAt = Date(timeIntervalSince1970: 1_000)
        newer.lastOpenedAt = Date(timeIntervalSince1970: 2_000)
        empty.lastOpenedAt = Date(timeIntervalSince1970: 3_000)

        #expect(Story.continueReading(in: [never, older, newer, empty]) === newer)
        #expect(Story.continueReading(in: [never]) == nil)
        #expect(Story.continueReading(in: []) == nil)
    }
}
