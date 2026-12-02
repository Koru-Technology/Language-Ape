import Foundation

/// A place in a story: a page (index into `Story.sortedPages`) and a paragraph on it, numbered the
/// way the reader numbers them (after `PageCleaner`).
nonisolated struct StoryLocation: Equatable, Hashable, Sendable {
    var pageIndex: Int
    var paragraphIndex: Int

    static let start = StoryLocation(pageIndex: 0, paragraphIndex: 0)
}

/// Where a study-list word was saved, so its Context can open the story there.
nonisolated enum SavedWordLocation {
    /// The word's location in a story whose pages have `pages` paragraphs (reader numbering).
    /// - A stored location wins when it still exists (pages may have been deleted or edited).
    /// - Otherwise the first paragraph containing the context sentence, ignoring case and
    ///   whitespace; then the first containing the term; then the story's start.
    static func locate(pageIndex: Int?, paragraphIndex: Int?, context: String, term: String,
                       pages: [[String]]) -> StoryLocation {
        if let pageIndex, pages.indices.contains(pageIndex) {
            let paragraph = paragraphIndex.flatMap { pages[pageIndex].indices.contains($0) ? $0 : nil } ?? 0
            return StoryLocation(pageIndex: pageIndex, paragraphIndex: paragraph)
        }
        for needle in [context, term] {
            let key = normalize(needle)
            guard !key.isEmpty else { continue }
            for (page, paragraphs) in pages.enumerated() {
                if let paragraph = paragraphs.firstIndex(where: { normalize($0).contains(key) }) {
                    return StoryLocation(pageIndex: page, paragraphIndex: paragraph)
                }
            }
        }
        return .start
    }

    /// Lowercased, with every run of whitespace (including line breaks) collapsed to one space.
    static func normalize(_ text: String) -> String {
        text.lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

extension SavedWordLocation {
    /// The location of `word` in `story`, with the story's pages numbered the way the reader shows them.
    static func locate(_ word: SavedWord, in story: Story) -> StoryLocation {
        let pages = story.sortedPages.map { PageCleaner.clean($0.paragraphs, title: story.title) }
        return locate(pageIndex: word.pageIndex, paragraphIndex: word.paragraphIndex,
                      context: word.context, term: word.term, pages: pages)
    }
}
