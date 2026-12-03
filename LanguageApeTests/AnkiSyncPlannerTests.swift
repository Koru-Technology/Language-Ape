import Foundation
import Testing
@testable import LanguageApe

/// The rules that decide what an Anki sync does. Pure, so every case is spelled out here; the
/// round trips through `AnkiSync` are in AnkiSyncTests.
struct AnkiSyncPlannerTests {
    typealias Fields = AnkiNoteFormat.Fields

    private func fields(_ term: String, translation: String = "", note: String = "", id: UUID) -> Fields {
        AnkiNoteFormat.fields(term: term, translation: translation, dictionaryForm: nil, context: "", note: note,
                              storyTitle: nil, wantsReverse: false, id: id)
    }

    private func word(_ term: String, translation: String = "", note: String = "", id: UUID = UUID(),
                      snapshot: Fields? = nil, interval: Int? = nil) -> AnkiLocalWord {
        AnkiLocalWord(id: id, key: SavedWord.makeKey(term: term),
                      fields: fields(term, translation: translation, note: note, id: id),
                      snapshot: snapshot, intervalDays: interval)
    }

    /// A word that was synced when its translation was `syncedTranslation`.
    private func syncedWord(_ term: String, translation: String, syncedTranslation: String? = nil,
                            id: UUID = UUID(), interval: Int? = 0) -> AnkiLocalWord {
        word(term, translation: translation, id: id,
             snapshot: fields(term, translation: syncedTranslation ?? translation, id: id), interval: interval)
    }

    private func note(_ noteID: Int, _ term: String, translation: String = "", linkedTo id: UUID?,
                      tags: [String] = [AnkiNoteFormat.tag], interval: Int? = 0) -> AnkiRemoteNote {
        var values = fields(term, translation: translation, id: id ?? UUID())
        values[.id] = id?.uuidString ?? ""
        return AnkiRemoteNote(noteID: noteID, fields: values, tags: tags, cardIDs: [noteID * 10],
                              intervalDays: interval)
    }

    // MARK: - Merging one field

    @Test func mergeTable() {
        // Never synced: a value beats an empty one, otherwise the app wins.
        #expect(AnkiSyncPlanner.merge(local: "a", remote: "a", base: nil) == "a")
        #expect(AnkiSyncPlanner.merge(local: "", remote: "anki", base: nil) == "anki")
        #expect(AnkiSyncPlanner.merge(local: "app", remote: "", base: nil) == "app")
        #expect(AnkiSyncPlanner.merge(local: "app", remote: "anki", base: nil) == "app")
        // Synced: whichever side changed wins; both changed → the app.
        #expect(AnkiSyncPlanner.merge(local: "old", remote: "new", base: "old") == "new")
        #expect(AnkiSyncPlanner.merge(local: "new", remote: "old", base: "old") == "new")
        #expect(AnkiSyncPlanner.merge(local: "app", remote: "anki", base: "old") == "app")
        #expect(AnkiSyncPlanner.merge(local: "", remote: "old", base: "old") == "")
    }

    // MARK: - Linked words and notes

    @Test func newWordIsAdded() {
        let markt = word("markt", translation: "market")
        let plan = AnkiSyncPlanner.plan(local: [markt], remote: [], noteTypeIsNew: true)
        #expect(plan.updates.count == 1)
        let update = plan.updates[0]
        #expect(update.noteID == nil)
        #expect(update.push == markt.fields)
        #expect(update.snapshot == markt.fields)
        #expect(update.intervalDays == 0)
        #expect(!plan.needsConfirmation)
    }

    @Test func agreementIsANoOp() {
        let markt = syncedWord("markt", translation: "market")
        let plan = AnkiSyncPlanner.plan(local: [markt], remote: [note(1, "markt", translation: "market", linkedTo: markt.id)],
                                        noteTypeIsNew: false)
        #expect(plan.isEmpty)
    }

    @Test func ankiEditIsPulled() {
        let markt = syncedWord("markt", translation: "market")
        let plan = AnkiSyncPlanner.plan(local: [markt],
                                        remote: [note(1, "markt", translation: "marketplace", linkedTo: markt.id)],
                                        noteTypeIsNew: false)
        let update = try! #require(plan.updates.first)
        #expect(update.pull == [.translation: "marketplace"])
        #expect(update.push.isEmpty)
        #expect(update.snapshot[.translation] == "marketplace")
    }

    @Test func appEditIsPushed() {
        let markt = syncedWord("markt", translation: "fair", syncedTranslation: "market")
        let plan = AnkiSyncPlanner.plan(local: [markt], remote: [note(1, "markt", translation: "market", linkedTo: markt.id)],
                                        noteTypeIsNew: false)
        let update = try! #require(plan.updates.first)
        #expect(update.push == [.translation: "fair"])
        #expect(update.pull.isEmpty)
    }

    @Test func conflictKeepsTheAppsValue() {
        let markt = syncedWord("markt", translation: "fair", syncedTranslation: "market")
        let plan = AnkiSyncPlanner.plan(local: [markt],
                                        remote: [note(1, "markt", translation: "bazaar", linkedTo: markt.id)],
                                        noteTypeIsNew: false)
        let update = try! #require(plan.updates.first)
        #expect(update.push == [.translation: "fair"])
        #expect(update.pull.isEmpty)
    }

    @Test func ankiEditToAnAppFieldIsKeptUntilTheAppChangesIt() {
        let markt = syncedWord("markt", translation: "market")
        var edited = note(1, "markt", translation: "market", linkedTo: markt.id)
        var values = edited.fields
        values[.term] = "Markt (de)"
        edited = AnkiRemoteNote(noteID: 1, fields: values, tags: edited.tags, cardIDs: edited.cardIDs, intervalDays: 0)
        let plan = AnkiSyncPlanner.plan(local: [markt], remote: [edited], noteTypeIsNew: false)
        #expect(plan.isEmpty, "Term is the app's, but the learner's edit in Anki stands")
    }

    @Test func reviewProgressComesBack() {
        let markt = syncedWord("markt", translation: "market", interval: 0)
        let plan = AnkiSyncPlanner.plan(local: [markt],
                                        remote: [note(1, "markt", translation: "market", linkedTo: markt.id, interval: 30)],
                                        noteTypeIsNew: false)
        let update = try! #require(plan.updates.first)
        #expect(update.intervalDays == 30)
        #expect(update.hasChanges)
        #expect(update.push.isEmpty && update.pull.isEmpty)
    }

    // MARK: - Deletions

    @Test func noteDeletedInAnkiDeletesTheWord() {
        let markt = syncedWord("markt", translation: "market")
        let kaas = syncedWord("kaas", translation: "cheese")
        let plan = AnkiSyncPlanner.plan(local: [markt, kaas],
                                        remote: [note(1, "kaas", translation: "cheese", linkedTo: kaas.id)],
                                        noteTypeIsNew: false)
        #expect(plan.deletedInAnki == [markt.id])
        #expect(!plan.needsConfirmation)
    }

    @Test func wordDeletedInTheAppRetiresItsNote() {
        let gone = note(1, "markt", linkedTo: UUID())
        let plan = AnkiSyncPlanner.plan(local: [], remote: [gone], noteTypeIsNew: false)
        #expect(plan.retire == [gone])
        #expect(plan.imports.isEmpty)
    }

    @Test func retiredNotesAreLeftAlone() {
        let retired = note(1, "markt", linkedTo: UUID(), tags: [AnkiNoteFormat.tag, AnkiNoteFormat.removedTag])
        #expect(AnkiSyncPlanner.plan(local: [], remote: [retired], noteTypeIsNew: false).isEmpty)
    }

    @Test func missingNoteTypeNeverDeletesWords() {
        let markt = syncedWord("markt", translation: "market")
        let plan = AnkiSyncPlanner.plan(local: [markt], remote: [], noteTypeIsNew: true)
        #expect(plan.deletedInAnki.isEmpty)
        #expect(plan.updates.first?.noteID == nil, "added again instead")
    }

    @Test func massDeletionNeedsConfirmation() {
        let words = (0..<10).map { syncedWord("woord\($0)", translation: "word") }
        let plan = AnkiSyncPlanner.plan(local: words, remote: [], noteTypeIsNew: false)
        #expect(plan.deletedInAnki.count == 10)
        #expect(plan.needsConfirmation)

        let notes = (0..<10).map { note($0 + 1, "woord\($0)", linkedTo: UUID()) }
        #expect(AnkiSyncPlanner.plan(local: [], remote: notes, noteTypeIsNew: false).needsConfirmation,
                "an empty library (iCloud still downloading) mustn't retire every card")
    }

    @Test func deletionLimit() {
        #expect(!AnkiSyncPlanner.exceedsDeletionLimit(5, of: 6))
        #expect(AnkiSyncPlanner.exceedsDeletionLimit(6, of: 6))
        #expect(!AnkiSyncPlanner.exceedsDeletionLimit(20, of: 100))
        #expect(AnkiSyncPlanner.exceedsDeletionLimit(21, of: 100))
    }

    // MARK: - Adoption, duplicates and imports

    @Test func resavedWordAdoptsItsRetiredNote() {
        let markt = word("markt", translation: "market")
        let retired = note(7, "markt", translation: "market", linkedTo: UUID(),
                           tags: [AnkiNoteFormat.tag, AnkiNoteFormat.removedTag], interval: 12)
        let plan = AnkiSyncPlanner.plan(local: [markt], remote: [retired], noteTypeIsNew: false)
        let update = try! #require(plan.updates.first)
        #expect(update.noteID == 7)
        #expect(update.revive)
        #expect(update.push == [.id: markt.id.uuidString])
        #expect(update.intervalDays == 12, "review history kept")
        #expect(plan.retire.isEmpty)
    }

    @Test func adoptionPrefersALiveNote() {
        let markt = word("markt")
        let retired = note(1, "markt", linkedTo: UUID(), tags: [AnkiNoteFormat.removedTag])
        let merged = note(2, "markt", linkedTo: UUID())
        let plan = AnkiSyncPlanner.plan(local: [markt], remote: [retired, merged], noteTypeIsNew: false)
        #expect(plan.updates.first?.noteID == 2)
        #expect(plan.retire.isEmpty, "the retired one is already retired")
    }

    @Test func syncedWordOnlyAdoptsNotesMadeInAnki() {
        let markt = syncedWord("markt", translation: "market")
        let otherWordsNote = note(1, "markt", linkedTo: UUID())
        let plan = AnkiSyncPlanner.plan(local: [markt], remote: [otherWordsNote], noteTypeIsNew: false)
        #expect(plan.deletedInAnki == [markt.id])
        #expect(plan.retire == [otherWordsNote])

        let handMade = note(2, "markt", translation: "market", linkedTo: nil)
        let relinked = AnkiSyncPlanner.plan(local: [markt], remote: [handMade], noteTypeIsNew: false)
        #expect(relinked.deletedInAnki.isEmpty)
        #expect(relinked.updates.first?.noteID == 2)
    }

    @Test func secondNoteForTheSameWordIsRetired() {
        let markt = syncedWord("markt", translation: "market")
        let first = note(1, "markt", translation: "market", linkedTo: markt.id)
        let second = note(2, "markt", translation: "market", linkedTo: markt.id)
        let plan = AnkiSyncPlanner.plan(local: [markt], remote: [second, first], noteTypeIsNew: false)
        #expect(plan.updates.first?.noteID == 1)
        #expect(plan.retire.map(\.noteID) == [2])
    }

    @Test func notesMadeInAnkiAreImportedOncePerTerm() {
        let kaas = note(1, "Kaas", translation: "cheese", linkedTo: nil)
        let kaasAgain = note(2, "kaas", translation: "cheese", linkedTo: nil)
        let empty = note(3, "  ", linkedTo: nil)
        let plan = AnkiSyncPlanner.plan(local: [], remote: [kaas, kaasAgain, empty], noteTypeIsNew: false)
        #expect(plan.imports.map(\.noteID) == [1])
        #expect(plan.retire.isEmpty, "hand-made notes are never retired")
    }

    @Test func handMadeNoteForAWordWithItsOwnNoteIsLeftAlone() {
        let markt = syncedWord("markt", translation: "market")
        let own = note(1, "markt", translation: "market", linkedTo: markt.id)
        let handMade = note(2, "markt", translation: "fair", linkedTo: nil)
        let plan = AnkiSyncPlanner.plan(local: [markt], remote: [own, handMade], noteTypeIsNew: false)
        #expect(plan.isEmpty)
    }

    @Test func secondPlanAfterApplyingIsEmpty() {
        let markt = syncedWord("markt", translation: "fair", syncedTranslation: "market")
        let remote = note(1, "markt", translation: "market", linkedTo: markt.id, interval: 3)
        let update = try! #require(AnkiSyncPlanner.plan(local: [markt], remote: [remote], noteTypeIsNew: false).updates.first)

        // Apply both sides as AnkiSync would.
        var localFields = markt.fields
        localFields.merge(update.pull) { $1 }
        let after = AnkiLocalWord(id: markt.id, key: markt.key, fields: localFields, snapshot: update.snapshot,
                                  intervalDays: update.intervalDays)
        var remoteFields = remote.fields
        remoteFields.merge(update.push) { $1 }
        let afterNote = AnkiRemoteNote(noteID: 1, fields: remoteFields, tags: remote.tags, cardIDs: remote.cardIDs,
                                       intervalDays: 3)
        #expect(AnkiSyncPlanner.plan(local: [after], remote: [afterNote], noteTypeIsNew: false).isEmpty)
    }
}
