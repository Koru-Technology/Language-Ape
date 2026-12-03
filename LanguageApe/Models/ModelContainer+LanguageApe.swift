import Foundation
import SwiftData

extension ModelContainer {
    /// Every SwiftData model in the app (`SchemaV4`). Add new models there, and change models only
    /// in ways iCloud sync allows; `CloudKitSchemaTests` checks.
    static let languageApeSchema = Schema(versionedSchema: SchemaV4.self)

    /// Where SwiftData has always kept the library.
    static var defaultStoreURL: URL { URL.applicationSupportDirectory.appending(path: "default.store") }

    /// The app's container. `inMemory` is for tests and UI-testing mode. On disk, older libraries
    /// are migrated first (`LibraryMigrationPlan`), then the store syncs through `cloudKitContainer`
    /// when there is one.
    static func languageApe(inMemory: Bool = false, storeURL: URL = defaultStoreURL,
                            cloudKitContainer: String? = CloudSync.containerIdentifier) throws -> ModelContainer {
        if inMemory {
            let configuration = ModelConfiguration(schema: languageApeSchema, isStoredInMemoryOnly: true,
                                                   cloudKitDatabase: .none)
            return try ModelContainer(for: languageApeSchema, configurations: [configuration])
        }
        try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try migrateIfNeeded(storeURL: storeURL)
        let database: ModelConfiguration.CloudKitDatabase = cloudKitContainer.map { .private($0) } ?? .none
        let configuration = ModelConfiguration(schema: languageApeSchema, url: storeURL, cloudKitDatabase: database)
        let container = try ModelContainer(for: languageApeSchema, configurations: [configuration])
        markMigrated(storeURL: storeURL)
        return container
    }

    /// Bring a library saved before iCloud sync up to date, on a local-only container.
    ///
    /// Runs once per store: a marker file beside it records that it's current. That matters because
    /// reopening a store that has synced without CloudKit makes Core Data treat it as read-only.
    /// The marker's name dates from `SchemaV3`, the first synced layout; later, additive versions
    /// are migrated by the syncing container itself (see `LibraryMigrationPlan`).
    static func migrateIfNeeded(storeURL: URL) throws {
        guard FileManager.default.fileExists(atPath: storeURL.path),
              !FileManager.default.fileExists(atPath: migratedMarker(for: storeURL).path)
        else { return }
        let configuration = ModelConfiguration(schema: languageApeSchema, url: storeURL, cloudKitDatabase: .none)
        _ = try ModelContainer(for: languageApeSchema, migrationPlan: LibraryMigrationPlan.self,
                               configurations: [configuration])
        markMigrated(storeURL: storeURL)
    }

    private static func migratedMarker(for storeURL: URL) -> URL {
        storeURL.deletingLastPathComponent().appending(path: "\(storeURL.lastPathComponent).schema-v3")
    }

    private static func markMigrated(storeURL: URL) {
        let marker = migratedMarker(for: storeURL)
        if !FileManager.default.fileExists(atPath: marker.path) {
            FileManager.default.createFile(atPath: marker.path, contents: Data())
        }
    }
}
