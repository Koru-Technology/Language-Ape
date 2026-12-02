import Foundation

/// Removes printed-page clutter from OCR text: the story title repeated at the top of the
/// page, page numbers, and running headers/footers. Only paragraphs at the very top or bottom
/// of a page are ever removed, so body text is never touched.
nonisolated enum PageCleaner {
    /// How many paragraphs at each edge of a page may be removed.
    private static let maxEdgeParagraphs = 2

    // MARK: - Single page

    /// Drop leading/trailing paragraphs that are page numbers or repeat `title`.
    /// Returns the input unchanged if cleaning would leave nothing.
    static func clean(_ paragraphs: [String], title: String?) -> [String] {
        let isClutter = { (paragraph: String) in
            isPageNumber(paragraph) || isScrap(paragraph)
                || (title.map { matchesTitle(paragraph, title: $0) } ?? false)
        }
        var result = paragraphs
        for _ in 0..<maxEdgeParagraphs {
            if let first = result.first, isClutter(first) { result.removeFirst() } else { break }
        }
        for _ in 0..<maxEdgeParagraphs {
            if let last = result.last, isClutter(last) { result.removeLast() } else { break }
        }
        return result.isEmpty ? paragraphs : result
    }

    /// Text form of `clean(_:title:)` for page text with paragraphs separated by a blank line.
    static func clean(text: String, title: String?) -> String {
        clean(paragraphs(of: text), title: title).joined(separator: "\n\n")
    }

    // MARK: - Multi-page

    /// Remove running headers/footers: a short first (or last) paragraph that appears on at least
    /// two pages, ignoring page numbers inside it ("12 · Chapter One" / "Chapter One · 13").
    static func removeRunningHeaders(_ pages: [[String]]) -> [[String]] {
        guard pages.count >= 2 else { return pages }
        func repeated(_ edge: ([String]) -> String?) -> Set<String> {
            var counts: [String: Int] = [:]
            for page in pages where page.count > 1 {
                guard let paragraph = edge(page), isShort(paragraph) else { continue }
                let key = normalize(paragraph)
                if !key.isEmpty { counts[key, default: 0] += 1 }
            }
            return Set(counts.filter { $0.value >= 2 }.keys)
        }
        let headers = repeated(\.first)
        let footers = repeated(\.last)
        return pages.map { page in
            var page = page
            if page.count > 1, let first = page.first, headers.contains(normalize(first)) { page.removeFirst() }
            if page.count > 1, let last = page.last, footers.contains(normalize(last)) { page.removeLast() }
            return page
        }
    }

    // MARK: - Title detection

    /// A heading to use as the story title: Vision's detected title if it's at the top of the page,
    /// otherwise a short first paragraph that doesn't read like a sentence.
    static func detectTitle(in paragraphs: [String], visionTitle: String?) -> String? {
        let candidates = clean(paragraphs, title: nil)   // skip a leading page number
        guard candidates.count > 1, let first = candidates.first else { return nil }
        if let visionTitle = visionTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !visionTitle.isEmpty, normalize(first).contains(normalize(visionTitle)) {
            return visionTitle
        }
        let trimmed = first.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isShort(trimmed), let last = trimmed.last, !sentenceEnders.contains(last) else { return nil }
        return trimmed
    }

    // MARK: - Classification

    /// "12", "- 12 -", "(12)", "Página 12", "p. 12", "blz. 12", "１２", "12 / 240".
    static func isPageNumber(_ paragraph: String) -> Bool {
        let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 16 else { return false }
        return text.wholeMatch(of: pageNumberPattern) != nil
    }

    /// A one- or two-character paragraph: OCR noise or a misread page number ("з" for "3").
    /// Only ever removed from the edge of a page. Kanji and kana are exempt, because a one- or
    /// two-character Japanese heading ("雪") is real text.
    static func isScrap(_ paragraph: String) -> Bool {
        let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 2 else { return false }
        return !text.unicodeScalars.contains { $0.properties.isIdeographic || (0x3040...0x30FF).contains($0.value) }
    }

    /// True when `paragraph` is the title, ignoring case, accents, punctuation and page numbers.
    /// A paragraph that ends like a sentence is never treated as a title, so a short opening
    /// sentence that was used as the story title stays in the text.
    static func matchesTitle(_ paragraph: String, title: String) -> Bool {
        let key = normalize(title)
        let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, isShort(trimmed), let last = trimmed.last,
              !sentenceEnders.contains(last) else { return false }
        return normalize(paragraph) == key
    }

    // MARK: - Helpers

    private static let sentenceEnders: Set<Character> = [".", "!", "?", "。", "！", "？", "…", ",", "、", ";", ":"]

    nonisolated(unsafe) private static let pageNumberPattern =
        /(?i)[\s\-–—·•(\[]*(?:page|pág\.?|página|pagina|blz\.?|bladzijde|p\.|s\.)?\s*[0-9０-９]{1,4}(?:\s*[\/|]\s*[0-9０-９]{1,4})?[\s\-–—·•)\]]*(?:頁|ページ)?/

    private static func isShort(_ paragraph: String) -> Bool {
        paragraph.count <= 80 && paragraph.split(whereSeparator: \.isWhitespace).count <= 12
    }

    /// Lowercased letters only: no digits, punctuation, whitespace or accents.
    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter }
    }

    static func paragraphs(of text: String) -> [String] {
        text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
