import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Whole syncs between an in-memory library and a fake Anki collection.
struct AnkiSyncTests {
    private let container: ModelContainer
    private let defaults: UserDefaults
    private let anki = FakeAnkiClient()
    private let sync: AnkiSync
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
        defaults = UserDefaults(suiteName: "anki-sync-\(UUID().uuidString)")!
        defaults.set(true, forKey: AnkiSettings.Key.enabled)
        defaults.set(false, forKey: AnkiSettings.Key.syncsWithAnkiWeb)
        let anki = anki
        sync = AnkiSync(container: container, defaults: defaults, makeClient: { _ in anki })
    }

    @discardableResult
    private func save(_ term: String, _ translation: String, context sentence: String = "",
                      story: Story? = nil) -> SavedWord {
        SavedWord.upsert(term: term, translation: translation, context: sentence, storyID: story?.id, in: context)
    }

    private func words() throws -> [SavedWord] {
        try context.fetch(FetchDescriptor<SavedWord>()).sorted { $0.term < $1.term }
    }

    private func word(_ term: String) throws -> SavedWord? {
        try words().first { $0.term == term }
    }

    private var summary: AnkiSync.Summary? {
        if case .synced(let summary) = sync.state { return summary }
        return nil
    }

    // MARK: - Adding

    @Test func savedWordsBecomeNotes() async throws {
        let story = Story(title: "Op de markt")
        context.insert(story)
        save("markt", "market", context: "We gaan naar de markt.", story: story)
        save("kaas", "cheese")

        await sync.sync()

        #expect(summary?.addedToAnki == 2)
        #expect(anki.decks.contains(AnkiSettings.defaultDeck))
        #expect(anki.models[AnkiNoteFormat.noteTypeName] == AnkiNoteFormat.Field.allCases.map(\.rawValue))
        let markt = try #require(anki.note("markt"))
        #expect(markt[.translation] == "market")
        #expect(markt[.context] == "We gaan naar de <b>markt</b>.")
        #expect(markt[.story] == "Op de markt")
        #expect(markt[.reverse] == "")
        #expect(markt.tags == [AnkiNoteFormat.tag])
        #expect(markt.deck == AnkiSettings.defaultDeck)
        #expect(markt.cards.count == 1, "recognition card only by default")

        let word = try #require(try word("markt"))
        #expect(markt[.id] == word.id.uuidString)
        #expect(!word.ankiSnapshot.isEmpty)
        #expect(word.ankiIntervalDays == 0)
    }

    @Test func earlierTemplatesAreUpgradedButEditedOnesKept() async throws {
        await sync.sync()   // creates the note type
        let name = AnkiNoteFormat.noteTypeName
        #expect(anki.templates[name] == AnkiNoteFormat.cardTemplates)

        anki.templates[name] = AnkiNoteFormat.earlierCardTemplates[0]
        await sync.sync()
        #expect(anki.templates[name] == AnkiNoteFormat.cardTemplates)

        let mine = [AnkiNoteFormat.CardTemplate(name: "Recognition", front: "{{Term}}", back: "{{Translation}}")]
        anki.templates[name] = mine
        await sync.sync()
        #expect(anki.templates[name] == mine)
    }

    @Test func aSecondSyncChangesNothing() async throws {
        save("markt", "market", context: "Naar de markt.")
        save("kaas", "cheese")
        await sync.sync()
        let writes = anki.writes
        let snapshots = try words().map(\.ankiSnapshot)

        await sync.sync()
        #expect(summary?.changeCount == 0)
        #expect(anki.writes == writes)
        #expect(try words().map(\.ankiSnapshot) == snapshots)
        #expect(!context.hasChanges)
    }

    @Test func productionCardsAreOptional() async throws {
        defaults.set(true, forKey: AnkiSettings.Key.productionCards)
        save("markt", "market")
        await sync.sync()
        #expect(anki.note("markt")?.cards.count == 2)

        save("kaas", "cheese")
        defaults.set(false, forKey: AnkiSettings.Key.productionCards)
        await sync.sync()
        #expect(anki.note("markt")?[.reverse] == "")
        #expect(anki.note("kaas")?.cards.count == 1)
    }

    // MARK: - Editing

    @Test func ankiEditsComeBack() async throws {
        save("markt", "market")
        await sync.sync()
        anki.edit("markt", .translation, html: "<div>market&nbsp;place</div>")
        anki.edit("markt", .note, html: "Every Saturday<br>on the square")

        await sync.sync()
        let word = try #require(try word("markt"))
        #expect(word.translation == "market place")
        #expect(word.note == "Every Saturday\non the square")
        #expect(summary?.updatedHere == 1)
        #expect(summary?.updatedInAnki == 0, "nothing to send back")
    }

    @Test func appEditsGoToAnki() async throws {
        let markt = save("markt", "market")
        await sync.sync()
        markt.translation = "fair"
        markt.note = "<not a tag>"

        await sync.sync()
        #expect(anki.note("markt")?[.translation] == "fair")
        #expect(anki.note("markt")?[.note] == "&lt;not a tag&gt;")
        #expect(summary?.updatedInAnki == 1)
    }

    @Test func whenBothSidesEditTheAppWins() async throws {
        let markt = save("markt", "market")
        await sync.sync()
        markt.translation = "fair"
        anki.edit("markt", .translation, html: "bazaar")

        await sync.sync()
        #expect(markt.translation == "fair")
        #expect(anki.note("markt")?[.translation] == "fair")
    }

    // MARK: - Deleting

    @Test func deletingInAnkiRemovesTheWord() async throws {
        save("markt", "market")
        save("kaas", "cheese")
        await sync.sync()
        anki.delete("markt")

        await sync.sync()
        #expect(try words().map(\.term) == ["kaas"])
        #expect(summary?.deletedHere == 1)
    }

    @Test func deletingInTheAppSuspendsTheCard() async throws {
        let markt = save("markt", "market")
        save("kaas", "cheese")
        await sync.sync()
        context.delete(markt)

        await sync.sync()
        let note = try #require(anki.note("markt"), "the note and its history stay")
        #expect(note.cards.allSatisfy { $0.isSuspended })
        #expect(note.tags.contains(AnkiNoteFormat.removedTag))
        #expect(summary?.removedFromAnki == 1)

        await sync.sync()
        #expect(summary?.changeCount == 0, "a retired note stays retired")
    }

    @Test func savingADeletedWordAgainRevivesItsCard() async throws {
        let markt = save("markt", "market")
        save("kaas", "cheese")
        await sync.sync()
        let noteID = try #require(anki.note("markt")?.id)
        anki.review("markt", intervalDays: 9)
        context.delete(markt)
        await sync.sync()

        let again = save("markt", "market")
        await sync.sync()
        let note = try #require(anki.notes[noteID])
        #expect(anki.notes.count == 2, "no new note")
        #expect(note[.id] == again.id.uuidString)
        #expect(!note.tags.contains(AnkiNoteFormat.removedTag))
        #expect(note.cards.allSatisfy { !$0.isSuspended })
        #expect(again.ankiIntervalDays == 9)
    }

    @Test func manyDeletionsWaitForConfirmation() async throws {
        for index in 0..<8 { save("woord\(index)", "word \(index)") }
        await sync.sync()
        for term in anki.notes.values.map({ AnkiNoteFormat.plainText(fromHTML: $0[.term]) }) { anki.delete(term) }

        await sync.sync()
        #expect(sync.state == .needsConfirmation(deletingWords: 8, removingNotes: 0))
        #expect(try words().count == 8, "nothing deleted yet")

        await sync.sync(confirmingDeletions: true)
        #expect(try words().isEmpty)
    }

    @Test func anEmptyLibraryDoesntRetireEveryCard() async throws {
        for index in 0..<8 { save("woord\(index)", "word \(index)") }
        await sync.sync()
        // A new Mac whose library hasn't come down from iCloud yet.
        let freshContainer = try ModelContainer.languageApe(inMemory: true)
        let anki = anki
        let fresh = AnkiSync(container: freshContainer, defaults: defaults, makeClient: { _ in anki })

        await fresh.sync()
        #expect(fresh.state == .needsConfirmation(deletingWords: 0, removingNotes: 8))
        #expect(anki.notes.values.allSatisfy { !$0.tags.contains(AnkiNoteFormat.removedTag) })
    }

    @Test func deletedNoteTypeAddsTheWordsAgain() async throws {
        save("markt", "market")
        await sync.sync()
        anki.notes.removeAll()
        anki.models.removeAll()

        await sync.sync()
        #expect(try words().count == 1)
        #expect(anki.note("markt") != nil)
    }

    // MARK: - From Anki

    @Test func notesMadeInAnkiJoinTheStudyList() async throws {
        await sync.sync()   // creates the note type
        let noteID = anki.addByHand(term: "fiets", translation: "<b>bike</b>", note: "Dutch staple")

        await sync.sync()
        let fiets = try #require(try word("fiets"))
        #expect(fiets.translation == "bike")
        #expect(fiets.note == "Dutch staple")
        #expect(fiets.storyID == nil)
        #expect(anki.notes[noteID]?[.id] == fiets.id.uuidString)
        #expect(summary?.importedFromAnki == 1)

        await sync.sync()
        #expect(summary?.changeCount == 0)
        #expect(try words().count == 1)
    }

    @Test func reviewsInAnkiMarkWordsKnown() async throws {
        let markt = save("markt", "market")
        await sync.sync()
        #expect(!markt.isKnown(thresholdDays: 21))

        anki.review("markt", intervalDays: 25)
        await sync.sync()
        #expect(markt.ankiIntervalDays == 25)
        #expect(markt.isKnown(thresholdDays: 21))
        #expect(!markt.isKnown(thresholdDays: 30))

        markt.knownOverride = false
        #expect(!markt.isKnown(thresholdDays: 21), "the learner's own choice wins")
    }

    @Test func mergedDuplicatesKeepTheirCard() async throws {
        // Saved on this Mac and synced…
        let mine = save("markt", "market")
        await sync.sync()
        let noteID = try #require(anki.note("markt")?.id)
        // …and earlier on an iPhone, arriving later through iCloud.
        let fromPhone = SavedWord(term: "markt", translation: "market", context: "", storyID: nil)
        fromPhone.createdAt = mine.createdAt.addingTimeInterval(-60)
        context.insert(fromPhone)

        await sync.sync()
        #expect(try words().map(\.id) == [fromPhone.id])
        #expect(anki.notes.count == 1)
        #expect(anki.notes[noteID]?[.id] == fromPhone.id.uuidString)
        #expect(anki.notes[noteID]?.tags.contains(AnkiNoteFormat.removedTag) == false)
    }

    // MARK: - Failures

    @Test func ankiNotRunning() async throws {
        save("markt", "market")
        anki.isRunning = false
        await sync.sync()
        #expect(sync.state == .failed(.notRunning))
        #expect(try word("markt")?.ankiSnapshot == "")
    }

    @Test func outdatedAnkiConnect() async {
        anki.apiVersion = 5
        await sync.sync()
        #expect(sync.state == .failed(.outdated(version: 5)))
    }

    @Test func oneFailingNoteDoesntStopTheRest() async throws {
        save("markt", "market")
        save("kaas", "cheese")
        anki.failingTerms = ["markt"]
        await sync.sync()
        #expect(summary?.addedToAnki == 1)
        #expect(summary?.failures.count == 1)
        #expect(try word("markt")?.ankiSnapshot == "", "tried again next time")

        anki.failingTerms = []
        await sync.sync()
        #expect(anki.note("markt") != nil)
    }

    @Test func wordsDeletedDuringASyncAreSkipped() async throws {
        save("kaas", "cheese")
        let markt = save("markt", "market")
        try context.save()
        let context = context
        anki.whileAdding = {
            context.delete(markt)
            try? context.save()
        }

        await sync.sync()
        #expect(summary != nil, "finished: \(sync.state)")
        #expect(try words().map(\.term) == ["kaas"])

        await sync.sync()
        #expect(anki.notes.count <= 2)
        #expect(try words().map(\.term) == ["kaas"])
    }

    @Test func laterRequestsDontPostponeADueSync() async throws {
        save("markt", "market")
        sync.schedule(after: .milliseconds(100))
        // iCloud chatter at launch: each would otherwise push the sync back.
        for _ in 0..<3 { sync.schedule(after: .seconds(30)) }
        try await Task.sleep(for: .milliseconds(600))
        #expect(anki.note("markt") != nil)
        sync.stop()
    }

    @Test func aRequestDuringASyncRunsAnotherAfterIt() async throws {
        save("markt", "market")
        anki.whileAdding = { [sync] in
            Task { await sync.sync() }   // arrives while the first sync waits on Anki
        }
        await sync.sync()
        save("kaas", "cheese")
        try await Task.sleep(for: .seconds(2))
        #expect(anki.note("kaas") != nil, "the follow-up sync picked up the new word")
        sync.stop()
    }

    @Test func ankiWebSyncsAroundChanges() async {
        defaults.set(true, forKey: AnkiSettings.Key.syncsWithAnkiWeb)
        save("markt", "market")
        await sync.sync()
        #expect(anki.webSyncs == 2, "before reading, and after changing")
        await sync.sync()
        #expect(anki.webSyncs == 3, "nothing changed, so no second sync")
    }
}
