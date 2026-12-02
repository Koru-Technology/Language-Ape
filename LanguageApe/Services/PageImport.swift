import Foundation

/// Turns a recognized page into the text and title shown in the import review.
/// Pure logic, kept out of `ImportReviewView` so the import rules are unit-tested.
nonisolated enum PageImport {
    struct Result: Equatable {
        var text: String
        /// For the first page of a new story: the title to suggest. Nil otherwise.
        var suggestedTitle: String?
    }

    /// Clean one recognized page.
    /// - On the first page of a new story, only a detected heading is removed (never an ordinary
    ///   first line), and it becomes the suggested title. Without a heading, the title is the
    ///   start of the cleaned text.
    /// - On other pages, paragraphs matching `storyTitle` and page numbers are removed.
    static func clean(_ recognized: RecognizedPage, isFirstPageOfNewStory: Bool,
                      storyTitle: String?, usesSpaces: Bool) -> Result {
        guard isFirstPageOfNewStory else {
            return Result(text: PageCleaner.clean(text: recognized.text, title: storyTitle), suggestedTitle: nil)
        }
        let heading = PageCleaner.detectTitle(in: PageCleaner.paragraphs(of: recognized.text),
                                              visionTitle: recognized.title)
        let text = PageCleaner.clean(text: recognized.text, title: heading)
        let title = defaultTitle(from: heading ?? PageCleaner.clean(text: recognized.text, title: nil),
                                 usesSpaces: usesSpaces)
        return Result(text: text, suggestedTitle: title)
    }

    /// The first non-empty line of the text, cut to about 60 characters.
    static func defaultTitle(from text: String, usesSpaces: Bool, limit: Int = 60) -> String {
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        guard line.count > limit else { return line }
        var cut = String(line.prefix(limit))
        if usesSpaces, let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > limit / 2 {
            cut = String(cut[..<space])
        }
        return cut.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) + "…"
    }
}
