import Foundation
import Testing
@testable import LanguageApe

/// Splitting long texts (EPUB chapters, articles) into reader pages.
struct ImportedDocumentTests {
    private func paragraph(words: Int, word: String = "woord") -> String {
        Array(repeating: word, count: words).joined(separator: " ")
    }

    @Test func shortParagraphsShareAPage() {
        let pages = ImportedDocument.paginate(["Een twee.", "  ", "Drie vier."], wordsPerPage: 10)
        #expect(pages == ["Een twee.\n\nDrie vier."])
    }

    @Test func pagesBreakBetweenParagraphs() {
        let pages = ImportedDocument.paginate([paragraph(words: 6), paragraph(words: 6), paragraph(words: 3)],
                                              wordsPerPage: 10)
        #expect(pages.count == 2)
        #expect(pages.map(ImportedDocument.wordCount) == [6, 9])
    }

    @Test func aLongParagraphSplitsBetweenSentences() {
        let sentence = "Dit is een zin van zeven woorden."
        let long = Array(repeating: sentence, count: 4).joined(separator: " ")   // 28 words
        let pages = ImportedDocument.paginate([long], wordsPerPage: 15)
        #expect(pages.count == 2)
        #expect(pages.allSatisfy { $0.hasSuffix("woorden.") })
        #expect(pages.map(ImportedDocument.wordCount).reduce(0, +) == 28)
    }

    @Test func nothingGivesNoPages() {
        #expect(ImportedDocument.paginate([]).isEmpty)
        #expect(ImportedDocument.paginate(["", " \n"]).isEmpty)
    }
}
