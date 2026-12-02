import Foundation
import SwiftData

extension ModelContainer {
    /// Every SwiftData model in the app. Add new models here so the app and tests share one schema.
    static let languageApeSchema = Schema([Story.self, StoryPage.self, SavedWord.self])

    /// The app's container. `inMemory` is for tests and UI-testing mode.
    static func languageApe(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: languageApeSchema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: languageApeSchema, configurations: [configuration])
    }
}
