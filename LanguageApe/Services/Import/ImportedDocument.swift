import Foundation
import NaturalLanguage

/// One page of an import that didn't come from the camera (PDF, EPUB, web article), before review.
nonisolated struct ImportedPage: Sendable, Equatable {
    /// The page's text, paragraphs separated by a blank line. Nil when the page has to be OCR'd.
    var text: String?
    /// An image of the page: OCR'd when `text` is nil (a scanned PDF page) and kept as the page's photo.
    var imageData: Data?

    static func text(_ text: String) -> ImportedPage { ImportedPage(text: text, imageData: nil) }
    static func image(_ data: Data) -> ImportedPage { ImportedPage(text: nil, imageData: data) }
}

/// What a PDF, EPUB or article importer hands to `ImportReviewView`.
nonisolated struct ImportedDocument: Sendable, Equatable {
    /// A suggested story title (the book's or article's), if the source has one.
    var title: String?
    var pages: [ImportedPage]

    /// About how many words make one reader page for sources without pages of their own (EPUB
    /// chapters, articles): roughly a printed page, so the comprehension bar and page turns feel normal.
    static let wordsPerPage = 250

    /// Group paragraphs into page texts of about `wordsPerPage` words. Pages break only between
    /// paragraphs, except that a paragraph longer than `wordsPerPage` is split between sentences.
    /// Empty paragraphs are dropped; each page's paragraphs are separated by a blank line.
    static func paginate(_ paragraphs: [String], wordsPerPage: Int = wordsPerPage) -> [String] {
        var pages: [String] = []
        var current: [String] = []
        var count = 0

        func flush() {
            if !current.isEmpty { pages.append(current.joined(separator: "\n\n")) }
            current = []
            count = 0
        }

        func add(_ piece: String, words: Int) {
            if count > 0, count + words > wordsPerPage { flush() }
            current.append(piece)
            count += words
        }

        for paragraph in paragraphs {
            let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let words = wordCount(trimmed)
            if words <= wordsPerPage {
                add(trimmed, words: words)
                continue
            }
            // A very long paragraph: fill pages sentence by sentence.
            var chunk: [String] = []
            var chunkWords = 0
            for sentence in sentences(of: trimmed) {
                let sentenceWords = wordCount(sentence)
                if chunkWords > 0, count + chunkWords + sentenceWords > wordsPerPage {
                    add(chunk.joined(separator: " "), words: chunkWords)
                    flush()
                    chunk = []
                    chunkWords = 0
                }
                chunk.append(sentence)
                chunkWords += sentenceWords
            }
            if !chunk.isEmpty { add(chunk.joined(separator: " "), words: chunkWords) }
        }
        flush()
        return pages
    }

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    private static func sentences(of text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        tokenizer.setLanguage(.dutch)
        return tokenizer.tokens(for: text.startIndex..<text.endIndex)
            .map { text[$0].trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

/// Why a PDF, EPUB or article couldn't be imported. The message is shown to the learner as is.
nonisolated struct ImportError: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
