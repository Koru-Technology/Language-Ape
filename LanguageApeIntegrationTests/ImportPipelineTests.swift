import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Photo → OCR → cleanup → saved story → reader, with real Vision OCR on rendered pages.
/// This is the path a captured page takes in `ImportReviewView` and then `ReaderView`.
@Suite(.serialized)
struct ImportPipelineTests {
    nonisolated static let riverTitle = "Het huis bij de rivier"
    nonisolated static let riverBody = [
        "Mijn opa woonde in een klein huis naast de rivier. Elke ochtend opende hij de ramen en luisterde naar het water.",
        "In de zomer zaten mijn neven en ik de hele middag aan de oever, op zoek naar platte stenen om te keilen.",
    ]
    nonisolated static let dutchTitle = "De oude molen"
    nonisolated static let dutchBody = [
        "Achter het dorp staat een oude molen. Vroeger maalde de molenaar daar elke dag graan voor het brood.",
        "Nu komen er vooral toeristen kijken. Ze maken foto's van de wieken en drinken koffie in het café.",
    ]

    private func recognize(_ blocks: [PageRenderer.Block]) async throws -> RecognizedPage {
        let image = try #require(PageRenderer.page(blocks))
        let data = try #require(PageRenderer.jpegData(image))
        return try await TextRecognizer.recognizePage(imageData: data)
    }

    @Test(arguments: [
        (riverTitle, riverBody, "12"),
        (dutchTitle, dutchBody, "- 7 -"),
        (dutchTitle, riverBody, "blz. 9"),
    ])
    func firstPageGetsTitleAndLosesClutter(title: String, body: [String], pageNumber: String) async throws {
        let blocks = [PageRenderer.Block.heading(title)] + body.map { .body($0) } + [.footer(pageNumber)]
        let recognized = try await recognize(blocks)
        let result = PageImport.clean(recognized, isFirstPageOfNewStory: true, storyTitle: nil)

        let suggested = try #require(result.suggestedTitle)
        #expect(OCRMatch.recall(of: title, in: suggested) >= 0.99, "Suggested title: \(suggested)")

        let paragraphs = PageCleaner.paragraphs(of: result.text)
        #expect(paragraphs.count == body.count, "Paragraphs: \(paragraphs)")
        #expect(OCRMatch.recall(of: body.joined(separator: " "), in: result.text) >= 0.9, "Text: \(result.text)")
        #expect(!paragraphs.contains { PageCleaner.isPageNumber($0) }, "Page number kept: \(paragraphs)")
        #expect(!paragraphs.contains { PageCleaner.matchesTitle($0, title: title) }, "Title kept: \(paragraphs)")
    }

    @Test func laterPagesDropRunningHeaderAndPageNumbers() async throws {
        let header = "Hoofdstuk een"
        var pages: [[String]] = []
        for (index, paragraph) in Self.riverBody.enumerated() {
            let blocks: [PageRenderer.Block] = [
                .init(text: header, fontSize: 32, centered: true, spaceBefore: 0),
                .body(paragraph),
                .footer("\(index + 2)"),
            ]
            let recognized = try await recognize(blocks)
            let cleaned = PageImport.clean(recognized, isFirstPageOfNewStory: false, storyTitle: Self.riverTitle)
            pages.append(PageCleaner.paragraphs(of: cleaned.text))
        }
        let result = PageCleaner.removeRunningHeaders(pages)
        for (page, body) in zip(result, Self.riverBody) {
            #expect(page.count == 1, "Expected only the body paragraph: \(page)")
            #expect(OCRMatch.recall(of: body, in: page.joined(separator: " ")) >= 0.9, "Page: \(page)")
        }
    }

    @Test func importedStoryIsSavedAndReadable() async throws {
        let blocks = [PageRenderer.Block.heading(Self.riverTitle)] + Self.riverBody.map { .body($0) }
        let image = try #require(PageRenderer.page(blocks))
        let data = try #require(PageRenderer.jpegData(image))
        let recognized = try await TextRecognizer.recognizePage(imageData: data)
        let cleaned = PageImport.clean(recognized, isFirstPageOfNewStory: true, storyTitle: nil)

        // Save the way ImportReviewView does, then read it back from a fresh context.
        let container = try ModelContainer.languageApe(inMemory: true)
        let story = Story(title: try #require(cleaned.suggestedTitle))
        container.mainContext.insert(story)
        story.appendPage(text: cleaned.text, imageData: data)
        try container.mainContext.save()

        let fetched = try #require(try ModelContext(container).fetch(FetchDescriptor<Story>()).first)
        #expect(fetched.sortedPages.count == 1)
        #expect(fetched.sortedPages.first?.imageData == data)

        let model = ReaderModel(story: fetched, translator: FakeTranslator())
        model.rebuildPage()
        let page = try #require(model.page)
        #expect(page.paragraphs.count == Self.riverBody.count)
        let words = Set(page.wordIndices.map { page.tokens[$0].text.lowercased() })
        #expect(words.isSuperset(of: ["opa", "rivier", "zomer", "stenen"]), "Words: \(words.sorted())")
    }

    @Test func savedWordInImportedTextIsHighlightedInOtherForms() async throws {
        let recognized = try await recognize(Self.dutchBody.map { .body($0) })
        let cleaned = PageImport.clean(recognized, isFirstPageOfNewStory: false, storyTitle: nil)
        let page = ReaderPage(paragraphs: PageCleaner.paragraphs(of: cleaned.text))
        // Saved in other forms than the ones printed on the page.
        let terms = [SavedTerm(term: "maakte", lemma: "", context: "Zij maakte soep."),
                     SavedTerm(term: "kwam", lemma: "", context: "Hij kwam laat.")]
        let words = page.tokenIndices(matching: terms).sorted().map { page.tokens[$0].text }
        #expect(words.contains("maken"), "Highlighted: \(words)")
        #expect(words.contains("komen"), "Highlighted: \(words)")
    }
}
