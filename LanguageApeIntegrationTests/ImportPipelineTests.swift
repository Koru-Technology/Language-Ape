import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Photo → OCR → cleanup → saved story → reader, with real Vision OCR on rendered pages.
/// This is the path a captured page takes in `ImportReviewView` and then `ReaderView`.
@Suite(.serialized)
struct ImportPipelineTests {
    nonisolated static let spanishTitle = "La casa del río"
    nonisolated static let spanishBody = [
        "Mi abuelo vivía en una casa pequeña al lado del río. Cada mañana abría las ventanas y escuchaba el agua.",
        "En verano, mis primos y yo pasábamos las tardes en la orilla, buscando piedras planas para lanzarlas.",
    ]
    nonisolated static let dutchTitle = "De oude molen"
    nonisolated static let dutchBody = [
        "Achter het dorp staat een oude molen. Vroeger maalde de molenaar daar elke dag graan voor het brood.",
        "Nu komen er vooral toeristen kijken. Ze maken foto's van de wieken en drinken koffie in het café.",
    ]

    private func recognize(_ blocks: [PageRenderer.Block], language: StudyLanguage) async throws -> RecognizedPage {
        let image = try #require(PageRenderer.page(blocks))
        let data = try #require(PageRenderer.jpegData(image))
        return try await TextRecognizer.recognizePage(imageData: data, language: language)
    }

    @Test(arguments: [
        (StudyLanguage.spanish, spanishTitle, spanishBody, "12"),
        (StudyLanguage.dutch, dutchTitle, dutchBody, "- 7 -"),
    ])
    func firstPageGetsTitleAndLosesClutter(language: StudyLanguage, title: String, body: [String],
                                           pageNumber: String) async throws {
        let blocks = [PageRenderer.Block.heading(title)] + body.map { .body($0) } + [.footer(pageNumber)]
        let recognized = try await recognize(blocks, language: language)
        let result = PageImport.clean(recognized, isFirstPageOfNewStory: true, storyTitle: nil,
                                      usesSpaces: language.usesSpaces)

        let suggested = try #require(result.suggestedTitle)
        #expect(OCRMatch.recall(of: title, in: suggested) >= 0.99, "Suggested title: \(suggested)")

        let paragraphs = PageCleaner.paragraphs(of: result.text)
        #expect(paragraphs.count == body.count, "Paragraphs: \(paragraphs)")
        #expect(OCRMatch.recall(of: body.joined(separator: " "), in: result.text) >= 0.9, "Text: \(result.text)")
        #expect(!paragraphs.contains { PageCleaner.isPageNumber($0) }, "Page number kept: \(paragraphs)")
        #expect(!paragraphs.contains { PageCleaner.matchesTitle($0, title: title) }, "Title kept: \(paragraphs)")
    }

    @Test func laterPagesDropRunningHeaderAndPageNumbers() async throws {
        let header = "Capítulo uno"
        var pages: [[String]] = []
        for (index, paragraph) in Self.spanishBody.enumerated() {
            let blocks: [PageRenderer.Block] = [
                .init(text: header, fontSize: 32, centered: true, spaceBefore: 0),
                .body(paragraph),
                .footer("\(index + 2)"),
            ]
            let recognized = try await recognize(blocks, language: .spanish)
            let cleaned = PageImport.clean(recognized, isFirstPageOfNewStory: false,
                                           storyTitle: Self.spanishTitle, usesSpaces: true)
            pages.append(PageCleaner.paragraphs(of: cleaned.text))
        }
        let result = PageCleaner.removeRunningHeaders(pages)
        for (page, body) in zip(result, Self.spanishBody) {
            #expect(page.count == 1, "Expected only the body paragraph: \(page)")
            #expect(OCRMatch.recall(of: body, in: page.joined(separator: " ")) >= 0.9, "Page: \(page)")
        }
    }

    @Test func importedStoryIsSavedAndReadable() async throws {
        let blocks = [PageRenderer.Block.heading(Self.spanishTitle)] + Self.spanishBody.map { .body($0) }
        let image = try #require(PageRenderer.page(blocks))
        let data = try #require(PageRenderer.jpegData(image))
        let recognized = try await TextRecognizer.recognizePage(imageData: data, language: .spanish)
        let cleaned = PageImport.clean(recognized, isFirstPageOfNewStory: true, storyTitle: nil, usesSpaces: true)

        // Save the way ImportReviewView does, then read it back from a fresh context.
        let container = try ModelContainer.languageApe(inMemory: true)
        let story = Story(title: try #require(cleaned.suggestedTitle), language: .spanish)
        container.mainContext.insert(story)
        story.appendPage(text: cleaned.text, imageData: data)
        try container.mainContext.save()

        let fetched = try #require(try ModelContext(container).fetch(FetchDescriptor<Story>()).first)
        #expect(fetched.sortedPages.count == 1)
        #expect(fetched.sortedPages.first?.imageData == data)

        let model = ReaderModel(story: fetched, translator: FakeTranslator())
        model.rebuildPage()
        let page = try #require(model.page)
        #expect(page.paragraphs.count == Self.spanishBody.count)
        let words = Set(page.wordIndices.map { page.tokens[$0].text.lowercased() })
        #expect(words.isSuperset(of: ["abuelo", "río", "verano", "piedras"]), "Words: \(words.sorted())")
    }

    @Test func japanesePageImportsWithoutSpaces() async throws {
        let title = "公園の朝"
        let body = "毎朝、私は近くの公園を散歩します。公園には大きな桜の木があります。"
        let recognized = try await recognize([
            .heading(title, fontName: "HiraginoSans-W6"),
            .body(body, fontName: "HiraginoSans-W3", size: 48),
        ], language: .japanese)
        let result = PageImport.clean(recognized, isFirstPageOfNewStory: true, storyTitle: nil, usesSpaces: false)
        #expect(!result.text.contains(" "), "Japanese text gained spaces: \(result.text)")
        let expected = body.filter { !$0.isPunctuation }
        let hits = expected.filter(result.text.contains).count
        #expect(Double(hits) / Double(expected.count) >= 0.85, "Text: \(result.text)")
    }
}
