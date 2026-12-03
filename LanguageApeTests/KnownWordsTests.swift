import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Known vs. still learning: the learner's choice, or Anki's interval against the threshold.
struct KnownWordsTests {
    @Test func rules() {
        #expect(!KnownWords.isKnown(override: nil, intervalDays: nil, thresholdDays: 21))
        #expect(!KnownWords.isKnown(override: nil, intervalDays: 20, thresholdDays: 21))
        #expect(KnownWords.isKnown(override: nil, intervalDays: 21, thresholdDays: 21))
        #expect(KnownWords.isKnown(override: true, intervalDays: nil, thresholdDays: 21))
        #expect(!KnownWords.isKnown(override: false, intervalDays: 400, thresholdDays: 21))
        #expect(!KnownWords.isKnown(override: nil, intervalDays: 0, thresholdDays: 0), "a new card is never known")
    }

    @Test func studyListFilter() {
        #expect(StudyListFilter.learning.includes(isKnown: false))
        #expect(!StudyListFilter.learning.includes(isKnown: true))
        #expect(StudyListFilter.known.includes(isKnown: true))
        #expect(!StudyListFilter.known.includes(isKnown: false))
        #expect(StudyListFilter.all.includes(isKnown: true) && StudyListFilter.all.includes(isKnown: false))
    }

    @Test func knownWordsAreNotHighlighted() throws {
        let container = try ModelContainer.languageApe(inMemory: true)
        let story = Story(title: "Test")
        container.mainContext.insert(story)
        story.appendPage(text: "Ik bel haar morgen op.", imageData: nil)
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()

        let morgen = SavedWord(term: "morgen", translation: "tomorrow", context: "Ik bel haar morgen op.", storyID: story.id)
        let haar = SavedWord(term: "haar", translation: "her", context: "Ik bel haar morgen op.", storyID: story.id)
        haar.ankiIntervalDays = 30
        // What ReaderView passes on: the words still being learned.
        let learning = [morgen, haar].filter { !$0.isKnown(thresholdDays: KnownWords.defaultThreshold) }
        model.updateSavedTerms(learning.map(\.savedTerm))
        let comprehension = try #require(model.comprehension)
        #expect(abs(comprehension - 4.0 / 5.0) < 0.0001, "only morgen counts as still being learned")
    }

    @Test func mergedDuplicatesKeepProgressButNotTheAnkiLink() throws {
        let container = try ModelContainer.languageApe(inMemory: true)
        let context = container.mainContext
        let older = SavedWord(term: "markt", translation: "market", context: "", storyID: nil)
        older.createdAt = Date(timeIntervalSince1970: 100)
        let newer = SavedWord(term: "markt", translation: "market", context: "", storyID: nil)
        newer.createdAt = Date(timeIntervalSince1970: 200)
        newer.knownOverride = true
        newer.ankiIntervalDays = 14
        newer.ankiSnapshot = #"{"Term":"markt"}"#
        context.insert(older)
        context.insert(newer)

        LibraryDeduplicator.mergeDuplicateWords(in: context)
        let survivor = try #require(try context.fetch(FetchDescriptor<SavedWord>()).first)
        #expect(survivor === older)
        #expect(survivor.knownOverride == true)
        #expect(survivor.ankiIntervalDays == 14)
        #expect(survivor.ankiSnapshot == "", "its note names the other word; AnkiSync relinks it")
    }

    @Test func thresholdSyncsAsANumber() {
        let defaults = UserDefaults(suiteName: "known-\(UUID().uuidString)")!
        let cloud = SettingsSyncTests.FakeCloud()
        let sync = SettingsSync(defaults: defaults, cloud: cloud)
        sync.start()
        defer { sync.stop() }

        defaults.set(30, forKey: KnownWords.thresholdKey)
        sync.localChanged()
        #expect(cloud.values[KnownWords.thresholdKey] as? Int == 30)

        let writes = cloud.writes
        sync.localChanged()
        #expect(cloud.writes == writes, "the same number doesn't echo")

        cloud.values[KnownWords.thresholdKey] = 10
        sync.cloudChanged(keys: [KnownWords.thresholdKey])
        #expect(defaults.integer(forKey: KnownWords.thresholdKey) == 10)
    }
}

/// Libraries from before Anki sync (`SchemaV3`) open with the new properties at their defaults.
struct SchemaV4MigrationTests {
    @Test func aSyncedVersion3LibraryOpens() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "migration-v3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "default.store")

        let schema = Schema(versionedSchema: SchemaV3.self)
        do {
            let container = try ModelContainer(for: schema, configurations: [
                ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            let story = SchemaV3.Story(title: "Markt")
            context.insert(story)
            let word = SchemaV3.SavedWord(key: "nl:kaas", term: "kaas")
            word.translation = "cheese"
            word.note = "Gouda"
            context.insert(word)
            try context.save()
        }
        // A V3 library is marked migrated; it may have synced, so it's opened only by the syncing
        // container, which migrates it to V4 itself.
        FileManager.default.createFile(atPath: folder.appending(path: "default.store.schema-v3").path, contents: Data())

        let container = try ModelContainer.languageApe(storeURL: url, cloudKitContainer: nil)
        let context = ModelContext(container)
        let kaas = try #require(try context.fetch(FetchDescriptor<SavedWord>()).first)
        #expect(kaas.translation == "cheese")
        #expect(kaas.note == "Gouda")
        #expect(kaas.knownOverride == nil)
        #expect(kaas.ankiIntervalDays == nil)
        #expect(kaas.ankiSnapshot == "")
        #expect(try context.fetchCount(FetchDescriptor<Story>()) == 1)

        kaas.knownOverride = true
        try context.save()
    }
}
