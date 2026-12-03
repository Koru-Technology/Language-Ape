import Foundation

/// Edit Line: replace the selected text in a page's stored text.
///
/// The reader shows a cleaned-up version of the stored text: `PageCleaner` drops clutter paragraphs at
/// the page's edges, and `ReaderPage` turns line breaks inside a paragraph into spaces. So the
/// selection is mapped back to the stored paragraph it came from, and everything outside the edited
/// paragraph(s) is kept exactly as stored (clutter included, since it may matter to the learner later).
nonisolated enum PageTextEdit {
    /// The page's new stored text, or nil when the selection can't be found in it.
    ///
    /// - Parameters:
    ///   - storedText: `StoryPage.text`, paragraphs separated by a blank line.
    ///   - displayText: `ReaderPage.text`, what the reader shows.
    ///   - range: The selection, in `displayText`.
    ///   - replacement: What the learner typed.
    static func replacing(_ range: Range<String.Index>, in displayText: String, with replacement: String,
                          storedText: String) -> String? {
        let stored = paragraphs(of: storedText)
        let normalized = stored.map(normalize)
        let shown = displayText.components(separatedBy: ReaderPage.paragraphSeparator)

        // Character offsets of the selection in the display text.
        let start = displayText.distance(from: displayText.startIndex, to: range.lowerBound)
        let end = displayText.distance(from: displayText.startIndex, to: range.upperBound)

        // Which shown paragraph each offset falls in, and where.
        var position = 0
        var startSpot: (paragraph: Int, offset: Int)?
        var endSpot: (paragraph: Int, offset: Int)?
        for (index, paragraph) in shown.enumerated() {
            let length = paragraph.count
            if startSpot == nil, start <= position + length { startSpot = (index, start - position) }
            if endSpot == nil, end <= position + length { endSpot = (index, end - position) }
            position += length + ReaderPage.paragraphSeparator.count
        }
        guard let startSpot, let endSpot else { return nil }

        // Map each shown paragraph to its stored paragraph, in order.
        var storedIndex: [Int] = []
        var next = 0
        for paragraph in shown[...endSpot.paragraph] {
            guard let found = normalized[next...].firstIndex(of: paragraph) else { return nil }
            storedIndex.append(found)
            next = found + 1
        }
        let first = storedIndex[startSpot.paragraph]
        let last = storedIndex[endSpot.paragraph]

        let prefix = normalized[first].prefix(startSpot.offset)
        let suffix = normalized[last].dropFirst(endSpot.offset)
        let edited = (String(prefix) + replacement + String(suffix)).trimmingCharacters(in: .whitespaces)

        var result = Array(stored[..<first])
        if !edited.isEmpty { result.append(edited) }
        result += stored[(last + 1)...]
        return result.joined(separator: ReaderPage.paragraphSeparator)
    }

    /// Stored paragraphs, as `StoryPage.paragraphs` reads them.
    private static func paragraphs(of text: String) -> [String] {
        text.components(separatedBy: ReaderPage.paragraphSeparator)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// A stored paragraph as the reader shows it (see `ReaderPage.init`).
    private static func normalize(_ paragraph: String) -> String {
        paragraph.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    }
}
