import Foundation
import SwiftData

/// The current, iCloud-ready library: `Story`, `StoryPage` and `SavedWord` as defined in Models/.
enum SchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] { [Story.self, StoryPage.self, SavedWord.self] }
}

/// Upgrades libraries saved before iCloud sync.
///
/// - V1 → V2 adds `id` to pages and saved words. Lightweight migration would give every existing
///   row the same default UUID, so `didMigrate` assigns fresh ones, then copies each page's photo
///   out of the database into `PageImageStore`.
/// - V2 → V3 drops the stored photos and `.unique` on `SavedWord.key`, and makes `Story.pages`
///   optional: the changes iCloud sync needs.
///
/// Run by `ModelContainer.languageApe` on a local-only container before sync starts.
enum LibraryMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self] }
    static var stages: [MigrationStage] { [v1ToV2, v2ToV3] }

    static let v1ToV2 = MigrationStage.custom(
        fromVersion: SchemaV1.self, toVersion: SchemaV2.self,
        willMigrate: nil,
        didMigrate: { context in
            let images = PageImageStore.shared
            for page in try context.fetch(FetchDescriptor<SchemaV2.StoryPage>()) {
                page.id = UUID()
                if let data = page.imageData {
                    images.save(data, for: page.id)
                    page.imageData = nil
                }
            }
            for word in try context.fetch(FetchDescriptor<SchemaV2.SavedWord>()) {
                word.id = UUID()
            }
            try context.save()
        })

    static let v2ToV3 = MigrationStage.lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self)
}
