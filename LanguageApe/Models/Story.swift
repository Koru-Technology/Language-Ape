import Foundation
import SwiftData

@Model
final class Story {
    var id: UUID = UUID()
    var title: String = ""
    var languageCode: String = StudyLanguage.spanish.code
    var createdAt: Date = Date.now
    var lastOpenedAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \StoryPage.story)
    var pages: [StoryPage] = []

    init(title: String, language: StudyLanguage, pages: [StoryPage] = []) {
        self.title = title
        self.languageCode = language.code
        self.pages = pages
    }

    var language: StudyLanguage { StudyLanguage(rawValue: languageCode) ?? .spanish }

    var sortedPages: [StoryPage] { pages.sorted { $0.index < $1.index } }

    /// Short preview of the first page.
    var preview: String {
        let text = sortedPages.first?.text ?? ""
        return String(text.prefix(140)).replacingOccurrences(of: "\n", with: " ")
    }

    func appendPage(text: String, imageData: Data?) {
        let next = (pages.map(\.index).max() ?? -1) + 1
        pages.append(StoryPage(index: next, text: text, imageData: imageData))
    }
}

@Model
final class StoryPage {
    var index: Int = 0
    /// Paragraphs separated by a blank line.
    var text: String = ""
    @Attribute(.externalStorage) var imageData: Data?
    var story: Story?

    init(index: Int, text: String, imageData: Data? = nil) {
        self.index = index
        self.text = text
        self.imageData = imageData
    }

    var paragraphs: [String] {
        text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
