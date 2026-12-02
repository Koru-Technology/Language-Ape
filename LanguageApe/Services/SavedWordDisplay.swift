import Foundation
import SwiftUI

/// Pure helpers behind the Saved Words screens: search matching and the source sentence with the
/// saved term highlighted.
nonisolated enum SavedWordDisplay {
    // MARK: - Search

    /// True when `query` is empty or appears in the term, its translation or the note
    /// (case- and accent-insensitive).
    static func matches(_ query: String, term: String, translation: String, note: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return [term, translation, note].contains {
            $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    // MARK: - Context highlighting

    /// The context sentence (line breaks joined as in the reader) and the ranges in it to
    /// highlight: the saved term in any form, matched the same way the reader matches it.
    static func highlightedRanges(of saved: SavedTerm, language: StudyLanguage)
        -> (text: String, ranges: [Range<String.Index>]) {
        let page = ReaderPage(paragraphs: [saved.context], language: language)
        let indices = page.tokenIndices(matching: [saved]).sorted()
        var ranges: [Range<String.Index>] = []
        for index in indices {
            let range = page.tokens[index].range
            if let last = ranges.last, last.upperBound == range.lowerBound {
                ranges[ranges.count - 1] = last.lowerBound..<range.upperBound
            } else {
                ranges.append(range)
            }
        }
        // Don't highlight a trailing or leading space of a run.
        ranges = ranges.compactMap { range in
            let trimmedStart = page.text[range].firstIndex { !$0.isWhitespace } ?? range.upperBound
            let trimmedEnd = page.text[range].lastIndex { !$0.isWhitespace }.map { page.text.index(after: $0) }
                ?? range.lowerBound
            return trimmedStart < trimmedEnd ? trimmedStart..<trimmedEnd : nil
        }
        return (page.text, ranges)
    }

    /// The context as an `AttributedString` with the saved term bold on a yellow background,
    /// like saved words in the reader.
    static func highlightedContext(of saved: SavedTerm, language: StudyLanguage) -> AttributedString {
        let (text, ranges) = highlightedRanges(of: saved, language: language)
        var attributed = AttributedString(text)
        for range in ranges {
            guard let lower = AttributedString.Index(range.lowerBound, within: attributed),
                  let upper = AttributedString.Index(range.upperBound, within: attributed) else { continue }
            attributed[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
            attributed[lower..<upper].backgroundColor = Color.yellow.opacity(0.35)
        }
        return attributed
    }
}
