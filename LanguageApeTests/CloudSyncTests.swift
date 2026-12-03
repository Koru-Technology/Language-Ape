import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// The library stays something iCloud sync accepts.
struct CloudKitSchemaTests {
    @Test func noAttributeIsUnique() {
        for entity in ModelContainer.languageApeSchema.entities {
            for attribute in entity.attributes {
                #expect(!attribute.isUnique, "\(entity.name).\(attribute.name) is unique; iCloud sync doesn't allow it")
            }
        }
    }

    @Test func everyRelationshipIsOptional() {
        for entity in ModelContainer.languageApeSchema.entities {
            for relationship in entity.relationships {
                #expect(relationship.isOptional,
                        "\(entity.name).\(relationship.name) must be optional for iCloud sync")
            }
        }
    }

    @Test func everyAttributeHasADefaultOrIsOptional() {
        for entity in ModelContainer.languageApeSchema.entities {
            for attribute in entity.attributes {
                #expect(attribute.isOptional || attribute.defaultValue != nil,
                        "\(entity.name).\(attribute.name) needs a default value or must be optional")
            }
        }
    }

    @Test func photosAreNotInTheDatabase() {
        let page = ModelContainer.languageApeSchema.entities.first { $0.name == "StoryPage" }
        #expect(page?.attributes.contains { $0.name == "imageData" } == false)
    }
}

/// Libraries saved before iCloud sync open, with photos moved to files.
struct LibraryMigrationTests {
    private func temporaryStoreURL() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "default.store")
    }

    /// Writes a library the way versions before iCloud sync did.
    private func makeVersion1Library(at url: URL, photo: Data) throws {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
        let context = ModelContext(container)
        let story = SchemaV1.Story(title: "Markt")
        context.insert(story)
        let first = SchemaV1.StoryPage(index: 0, text: "Eerste pagina.", imageData: photo)
        let second = SchemaV1.StoryPage(index: 1, text: "Tweede pagina.")
        first.story = story
        second.story = story
        context.insert(first)
        context.insert(second)
        let other = SchemaV1.Story(title: "Brief")
        context.insert(other)
        let page = SchemaV1.StoryPage(index: 0, text: "Beste meneer,")
        page.story = other
        context.insert(page)
        for term in ["markt", "kaas"] {
            let word = SchemaV1.SavedWord(key: "nl:\(term)", term: term)
            word.translation = "EN(\(term))"
            word.note = "note \(term)"
            word.storyID = story.id
            context.insert(word)
        }
        try context.save()
    }

    @Test func migratesAVersion1Library() throws {
        let url = try temporaryStoreURL()
        let photo = Data((0..<2048).map { UInt8($0 % 251) })
        try makeVersion1Library(at: url, photo: photo)

        let container = try ModelContainer.languageApe(storeURL: url, cloudKitContainer: nil)
        let context = ModelContext(container)

        let stories = try context.fetch(FetchDescriptor<Story>()).sorted { $0.title < $1.title }
        #expect(stories.map(\.title) == ["Brief", "Markt"])
        let markt = try #require(stories.last)
        #expect(markt.sortedPages.map(\.text) == ["Eerste pagina.", "Tweede pagina."])
        #expect(markt.sortedPages.first?.imageData == photo)
        #expect(markt.sortedPages.last?.imageData == nil)

        let pages = try context.fetch(FetchDescriptor<StoryPage>())
        #expect(Set(pages.map(\.id)).count == 3, "every page needs its own id")

        let words = try context.fetch(FetchDescriptor<SavedWord>())
        #expect(Set(words.map(\.term)) == ["markt", "kaas"])
        #expect(Set(words.map(\.id)).count == 2, "every word needs its own id")
        #expect(words.allSatisfy { $0.storyID == markt.id && $0.note == "note \($0.term)" })

        // The same word twice is allowed now (iCloud brings these; LibraryDeduplicator merges them).
        context.insert(SavedWord(term: "markt", translation: "market", context: "", storyID: nil))
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<SavedWord>()) == 3)
    }

    /// A library written by the real pre-iCloud app (commit 276724a), so the `SchemaV1` snapshot
    /// is checked against what users actually have on disk.
    @Test func migratesALibrarySavedByThePreviousVersion() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/library-v1")
        guard FileManager.default.fileExists(atPath: fixture.path) else {
            try Test.cancel("The fixture isn't readable from this test host.")   // physical device
        }
        let url = try temporaryStoreURL()
        let folder = url.deletingLastPathComponent()
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.copyItem(at: fixture, to: folder)

        let container = try ModelContainer.languageApe(storeURL: url, cloudKitContainer: nil)
        let context = ModelContext(container)
        let stories = try context.fetch(FetchDescriptor<Story>())
        #expect(Set(stories.map(\.title)) == ["Markt", "Brief"])
        let markt = try #require(stories.first { $0.title == "Markt" })
        #expect(markt.id == UUID(uuidString: "11111111-1111-1111-1111-111111111111"))
        #expect(markt.themeOverride == "book")
        #expect(markt.sortedPages.map(\.text) == ["Eerste pagina.", "Tweede pagina.", "Derde pagina."])
        #expect(markt.sortedPages[0].imageData == Data(repeating: 7, count: 2_000))
        #expect(markt.sortedPages[1].imageData == Data((0..<200_000).map { UInt8($0 % 13) }))
        #expect(markt.sortedPages[2].imageData == nil)

        let words = try context.fetch(FetchDescriptor<SavedWord>())
        #expect(Set(words.map(\.key)) == ["nl:markt", "nl:kaas"])
        #expect(Set(words.map(\.id)).count == 2)
        let kaas = try #require(words.first { $0.term == "kaas" })
        #expect(kaas.note == "Gouda")
        #expect(kaas.translation == "cheese")
        #expect(kaas.storyID == markt.id)
        #expect(words.first { $0.term == "markt" }?.pageIndex == 0)
    }

    @Test func opensAgainAfterMigrating() throws {
        let url = try temporaryStoreURL()
        try makeVersion1Library(at: url, photo: Data([1, 2, 3]))
        _ = try ModelContainer.languageApe(storeURL: url, cloudKitContainer: nil)
        let again = try ModelContainer.languageApe(storeURL: url, cloudKitContainer: nil)
        #expect(try ModelContext(again).fetchCount(FetchDescriptor<Story>()) == 2)
    }

    @Test func createsANewLibrary() throws {
        let url = try temporaryStoreURL()
        let container = try ModelContainer.languageApe(storeURL: url, cloudKitContainer: nil)
        let context = ModelContext(container)
        let story = Story(title: "Nieuw")
        context.insert(story)
        story.appendPage(text: "Hallo.", imageData: nil)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<StoryPage>()) == 1)
    }
}

/// Words saved on two devices merge into one.
struct LibraryDeduplicatorTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
    }

    @discardableResult
    private func word(_ term: String, translation: String = "", note: String = "", createdAt: Date,
                      id: UUID = UUID(), pageIndex: Int? = nil) -> SavedWord {
        let word = SavedWord(term: term, translation: translation, context: "", storyID: nil)
        word.note = note
        word.createdAt = createdAt
        word.id = id
        word.pageIndex = pageIndex
        context.insert(word)
        return word
    }

    @Test func keepsTheOldestAndFillsInMissingFields() throws {
        let older = word("Markt", translation: "market", createdAt: Date(timeIntervalSince1970: 100))
        word("markt", translation: "fair", note: "Saturday", createdAt: Date(timeIntervalSince1970: 200), pageIndex: 2)
        word("kaas", translation: "cheese", createdAt: .now)

        #expect(LibraryDeduplicator.mergeDuplicateWords(in: context) == 1)
        let words = try context.fetch(FetchDescriptor<SavedWord>())
        #expect(words.count == 2)
        let markt = try #require(words.first { $0.key == "nl:markt" })
        #expect(markt === older)
        #expect(markt.translation == "market")
        #expect(markt.note == "Saturday")
        #expect(markt.pageIndex == 2)

        #expect(LibraryDeduplicator.mergeDuplicateWords(in: context) == 0)
    }

    @Test func picksTheSameSurvivorOnEveryDevice() throws {
        let date = Date(timeIntervalSince1970: 500)
        let low = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let high = UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000000")!
        // Inserted in the opposite order to the id order.
        word("huis", translation: "b", createdAt: date, id: high)
        word("huis", translation: "a", createdAt: date, id: low)
        LibraryDeduplicator.mergeDuplicateWords(in: context)
        let survivor = try #require(try context.fetch(FetchDescriptor<SavedWord>()).first)
        #expect(survivor.id == low)
        #expect(survivor.translation == "a")
    }
}

/// Page photos as local files.
struct PageImageStoreTests {
    private let store = PageImageStore(
        directory: FileManager.default.temporaryDirectory.appending(path: "images-\(UUID().uuidString)"))

    @Test func roundTripsAndDeletes() {
        let id = UUID()
        #expect(store.data(for: id) == nil)
        store.save(Data([1, 2, 3]), for: id)
        #expect(store.data(for: id) == Data([1, 2, 3]))
        #expect(store.storedPageIDs() == [id])
        store.save(nil, for: id)
        #expect(store.data(for: id) == nil)
        #expect(store.storedPageIDs().isEmpty)
    }

    @Test func removesOrphans() {
        let kept = UUID(), orphan = UUID()
        store.save(Data([1]), for: kept)
        store.save(Data([2]), for: orphan)
        store.removeOrphans(keeping: [kept])
        #expect(store.storedPageIDs() == [kept])
        #expect(store.data(for: orphan) == nil)
    }

    @Test func storyPagePhotosGoThroughTheStore() throws {
        let container = try ModelContainer.languageApe(inMemory: true)
        let story = Story(title: "Foto")
        container.mainContext.insert(story)
        story.appendPage(text: "Een", imageData: Data([9, 9]))
        let page = try #require(story.sortedPages.first)
        #expect(PageImageStore.shared.data(for: page.id) == Data([9, 9]))
        story.deletePage(page)
        #expect(PageImageStore.shared.data(for: page.id) == nil)
    }
}

/// Theme, font and reveal mode follow the learner between devices; text size doesn't.
struct SettingsSyncTests {
    final class FakeCloud: KeyValueStore {
        var values: [String: Any] = [:]
        var writes = 0
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) {
            writes += 1
            values[key] = value
        }
        func synchronize() -> Bool { true }
    }

    private let defaults: UserDefaults
    private let cloud = FakeCloud()

    init() {
        let suite = "settings-sync-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }

    @Test func aNewDeviceTakesTheCloudSettings() {
        defaults.set("light", forKey: ReaderAppearance.Key.theme)
        cloud.values[ReaderAppearance.Key.theme] = "book"
        let sync = SettingsSync(defaults: defaults, cloud: cloud)
        sync.start()
        defer { sync.stop() }
        #expect(defaults.string(forKey: ReaderAppearance.Key.theme) == "book")
    }

    @Test func localSettingsUploadWhenTheCloudHasNone() {
        defaults.set("dark", forKey: ReaderAppearance.Key.theme)
        defaults.set(30.0, forKey: ReaderAppearance.Key.fontSize)
        let sync = SettingsSync(defaults: defaults, cloud: cloud)
        sync.start()
        defer { sync.stop() }
        #expect(cloud.values[ReaderAppearance.Key.theme] as? String == "dark")
        #expect(cloud.values[ReaderAppearance.Key.fontSize] == nil, "text size stays per device")
    }

    @Test func changesFlowBothWaysWithoutEchoing() {
        let sync = SettingsSync(defaults: defaults, cloud: cloud)
        sync.start()
        defer { sync.stop() }

        defaults.set("immediate", forKey: PopoverRevealMode.key)
        sync.localChanged()
        #expect(cloud.values[PopoverRevealMode.key] as? String == "immediate")

        cloud.values[ReaderAppearance.Key.font] = "georgia"
        sync.cloudChanged(keys: [ReaderAppearance.Key.font])
        #expect(defaults.string(forKey: ReaderAppearance.Key.font) == "georgia")

        let writes = cloud.writes
        sync.localChanged()   // nothing new locally
        #expect(cloud.writes == writes)
    }
}
