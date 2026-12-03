import Foundation
import SwiftData

/// The first iCloud-ready library (commit 17a6c45), before Anki sync. A frozen snapshot: never edit
/// it, or existing libraries stop matching and can't be migrated. See `LibraryMigrationPlan`.
enum SchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] { [Story.self, StoryPage.self, SavedWord.self] }

    @Model
    final class Story {
        var id: UUID = UUID()
        var title: String = ""
        var languageCode: String = "nl"
        var createdAt: Date = Date.now
        var lastOpenedAt: Date?
        var lastPageIndex: Int = 0
        var lastParagraphIndex: Int = 0
        var themeOverride: String?
        var fontOverride: String?
        @Relationship(deleteRule: .cascade, inverse: \StoryPage.story)
        var pages: [StoryPage]? = []

        init(title: String) { self.title = title }
    }

    @Model
    final class StoryPage {
        var id: UUID = UUID()
        var index: Int = 0
        var text: String = ""
        var story: Story?

        init(index: Int, text: String) {
            self.index = index
            self.text = text
        }
    }

    @Model
    final class SavedWord {
        var id: UUID = UUID()
        var key: String = ""
        var term: String = ""
        var translation: String = ""
        var languageCode: String = "nl"
        var context: String = ""
        var storyID: UUID?
        var createdAt: Date = Date.now
        var lemma: String = ""
        var note: String = ""
        var pageIndex: Int?
        var paragraphIndex: Int?

        init(key: String, term: String) {
            self.key = key
            self.term = term
        }
    }
}
