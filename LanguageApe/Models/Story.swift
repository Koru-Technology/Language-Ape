import Foundation
import SwiftData

@Model
final class Story {
    var id: UUID = UUID()
    var title: String = ""
    /// Always "nl". Kept from when the app supported several languages, so existing libraries
    /// don't need a migration; the library only shows Dutch stories.
    var languageCode: String = Dutch.code
    var createdAt: Date = Date.now
    var lastOpenedAt: Date?
    /// Reading position: the page (index into `sortedPages`) and the paragraph at the top of the
    /// screen when the reader last scrolled. Saved by `ReaderModel`.
    var lastPageIndex: Int = 0
    var lastParagraphIndex: Int = 0
    /// This story's reading theme and font (`ReaderTheme` / `ReaderFont` raw values); nil uses the
    /// global setting. See `ReaderAppearance.resolve`.
    var themeOverride: String?
    var fontOverride: String?
    /// Optional because iCloud sync requires every relationship to be. Use `sortedPages`, `pageCount`
    /// and the page methods below rather than reading this directly.
    @Relationship(deleteRule: .cascade, inverse: \StoryPage.story)
    var pages: [StoryPage]? = []

    init(title: String, pages: [StoryPage] = []) {
        self.title = title
        self.languageCode = Dutch.code
        self.pages = pages
    }

    // MARK: - Reading position

    /// `lastPageIndex`, clamped to the pages that exist now (pages can be deleted).
    var resumePageIndex: Int { min(max(lastPageIndex, 0), max(pageCount - 1, 0)) }

    /// "Page 2 of 5", for the library.
    var readingProgress: String { "Page \(resumePageIndex + 1) of \(max(pageCount, 1))" }

    var pageCount: Int { pages?.count ?? 0 }

    /// The story to offer under "Continue Reading": the most recently opened one with pages.
    static func continueReading(in stories: [Story]) -> Story? {
        stories.filter { $0.lastOpenedAt != nil && $0.pageCount > 0 }
            .max { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }
    }

    var sortedPages: [StoryPage] { (pages ?? []).sorted { $0.index < $1.index } }

    /// Short preview of the first page.
    var preview: String {
        let text = sortedPages.first?.text ?? ""
        return String(text.prefix(140)).replacingOccurrences(of: "\n", with: " ")
    }

    func appendPage(text: String, imageData: Data?) {
        let next = ((pages ?? []).map(\.index).max() ?? -1) + 1
        let page = StoryPage(index: next, text: text, imageData: imageData)
        pages = (pages ?? []) + [page]
    }

    // MARK: - Page editing

    /// Reorder pages like `List.onMove`, with offsets into `sortedPages`. Indexes become 0…n-1.
    func movePages(fromOffsets source: IndexSet, toOffset destination: Int) {
        var ordered = sortedPages
        ordered.move(fromOffsets: source, toOffset: destination)
        Self.reindex(ordered)
    }

    /// Delete one page and close the gap so indexes stay 0…n-1.
    func deletePage(_ page: StoryPage) {
        let remaining = sortedPages.filter { $0 !== page }
        pages?.removeAll { $0 === page }
        PageImageStore.shared.delete(for: page.id)
        page.modelContext?.delete(page)
        Self.reindex(remaining)
    }

    /// Replace a page's text (paragraphs separated by a blank line), trimming outer whitespace.
    func updateText(of page: StoryPage, to text: String) {
        guard (pages ?? []).contains(where: { $0 === page }) else { return }
        page.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Remove this story's photo files; call before deleting the story (pages cascade).
    func deletePhotos() {
        for page in pages ?? [] { PageImageStore.shared.delete(for: page.id) }
    }

    private static func reindex(_ ordered: [StoryPage]) {
        for (index, page) in ordered.enumerated() where page.index != index {
            page.index = index
        }
    }
}

@Model
final class StoryPage {
    /// Names the page's photo file in `PageImageStore`.
    var id: UUID = UUID()
    var index: Int = 0
    /// Paragraphs separated by a blank line.
    var text: String = ""
    var story: Story?

    init(index: Int, text: String, imageData: Data? = nil) {
        self.id = UUID()
        self.index = index
        self.text = text
        if let imageData { PageImageStore.shared.save(imageData, for: id) }
    }

    /// The original photo. Kept on this device only (see `PageImageStore`), so pages synced from
    /// another device have none.
    var imageData: Data? {
        get { PageImageStore.shared.data(for: id) }
        set { PageImageStore.shared.save(newValue, for: id) }
    }

    var paragraphs: [String] {
        text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
