import Foundation
import Testing
@testable import LanguageApe

/// An in-memory Anki collection behind the `AnkiClient` API, with helpers to act as the learner
/// would in Anki (edit, review, delete, add notes by hand).
final class FakeAnkiClient: AnkiClient {
    struct Card: Equatable {
        var id: Int
        var interval = 0
        var queue = 0
        var isSuspended: Bool { queue == -1 }
    }

    struct Note: Equatable {
        var id: Int
        var model: String
        var deck: String
        var fields: [String: String]
        var tags: [String]
        var cards: [Card]

        subscript(field: AnkiNoteFormat.Field) -> String { fields[field.rawValue] ?? "" }
    }

    var isRunning = true
    var apiVersion = 6
    var decks: Set<String> = ["Default"]
    var models: [String: [String]] = [:]
    var templates: [String: [AnkiNoteFormat.CardTemplate]] = [:]
    var notes: [Int: Note] = [:]
    /// Calls that change the collection (not reads), to check that a sync with nothing to do writes nothing.
    var writes = 0
    var webSyncs = 0
    /// `addNote` fails for these terms.
    var failingTerms: Set<String> = []
    /// Runs inside `addNote`: the learner doing something while the sync waits on Anki.
    var whileAdding: (() -> Void)?
    private var nextID = 1_000

    // MARK: - Learner actions

    func note(_ term: String) -> Note? {
        notes.values.first { AnkiNoteFormat.plainText(fromHTML: $0[.term]) == term }
    }

    func edit(_ term: String, _ field: AnkiNoteFormat.Field, html: String) {
        guard let id = note(term)?.id else { return }
        notes[id]?.fields[field.rawValue] = html
    }

    func review(_ term: String, intervalDays: Int) {
        guard let id = note(term)?.id else { return }
        for index in notes[id]!.cards.indices { notes[id]!.cards[index].interval = intervalDays }
    }

    func delete(_ term: String) {
        guard let id = note(term)?.id else { return }
        notes[id] = nil
    }

    /// A note the learner adds in Anki with the app's note type (no LanguageApeID).
    @discardableResult
    func addByHand(term: String, translation: String, note: String = "") -> Int {
        let id = makeID()
        notes[id] = Note(id: id, model: AnkiNoteFormat.noteTypeName, deck: AnkiSettings.defaultDeck,
                         fields: ["Term": term, "Translation": translation, "Note": note],
                         tags: [], cards: [Card(id: makeID())])
        return id
    }

    private func makeID() -> Int {
        nextID += 1
        return nextID
    }

    private func check() throws {
        guard isRunning else { throw AnkiSyncError.notRunning }
    }

    private func cardsFor(fields: [String: String]) -> [Card] {
        var cards = [Card(id: makeID())]
        if !(fields["Reverse"] ?? "").isEmpty { cards.append(Card(id: makeID())) }
        return cards
    }

    // MARK: - AnkiClient

    func version() async throws -> Int {
        try check()
        return apiVersion
    }

    func syncWithAnkiWeb() async throws {
        try check()
        webSyncs += 1
    }

    func deckNames() async throws -> [String] {
        try check()
        return Array(decks)
    }

    func createDeck(_ name: String) async throws {
        try check()
        writes += 1
        decks.insert(name)
    }

    func modelNames() async throws -> [String] {
        try check()
        return Array(models.keys)
    }

    func modelFieldNames(_ modelName: String) async throws -> [String] {
        try check()
        return models[modelName] ?? []
    }

    func createModel(name: String, fields: [String], css: String, templates: [AnkiNoteFormat.CardTemplate]) async throws {
        try check()
        writes += 1
        models[name] = fields
        self.templates[name] = templates
    }

    func modelTemplates(_ modelName: String) async throws -> [AnkiNoteFormat.CardTemplate] {
        try check()
        return templates[modelName] ?? []
    }

    func updateModelTemplates(_ modelName: String, templates updated: [AnkiNoteFormat.CardTemplate]) async throws {
        try check()
        guard var current = templates[modelName] else { throw AnkiSyncError.anki("model was not found") }
        writes += 1
        for template in updated {
            if let index = current.firstIndex(where: { $0.name == template.name }) { current[index] = template }
        }
        templates[modelName] = current
    }

    func addModelField(modelName: String, fieldName: String, index: Int) async throws {
        try check()
        writes += 1
        guard var fields = models[modelName] else { return }
        fields.insert(fieldName, at: min(index, fields.count))
        models[modelName] = fields
    }

    func findNotes(query: String) async throws -> [Int] {
        try check()
        #expect(query == AnkiNoteFormat.searchQuery)
        return notes.values.filter { $0.model == AnkiNoteFormat.noteTypeName }.map(\.id).sorted()
    }

    func notesInfo(_ noteIDs: [Int]) async throws -> [AnkiNoteInfo] {
        try check()
        return noteIDs.compactMap { notes[$0] }.map {
            AnkiNoteInfo(noteID: $0.id, modelName: $0.model, fields: $0.fields, tags: $0.tags, cardIDs: $0.cards.map(\.id))
        }
    }

    func cardsInfo(_ cardIDs: [Int]) async throws -> [AnkiCardInfo] {
        try check()
        let wanted = Set(cardIDs)
        return notes.values.flatMap { note in
            note.cards.filter { wanted.contains($0.id) }
                .map { AnkiCardInfo(cardID: $0.id, noteID: note.id, interval: $0.interval, queue: $0.queue) }
        }
    }

    func addNote(deck: String, modelName: String, fields: [String: String], tags: [String]) async throws -> Int {
        try check()
        guard decks.contains(deck), models[modelName] != nil else { throw AnkiSyncError.anki("deck or model missing") }
        if let whileAdding {
            self.whileAdding = nil
            whileAdding()
            // Really suspend, so whatever it started runs while this call is "in flight".
            try? await Task.sleep(for: .milliseconds(50))
        }
        if failingTerms.contains(AnkiNoteFormat.plainText(fromHTML: fields["Term"] ?? "")) {
            throw AnkiSyncError.anki("cannot create note")
        }
        writes += 1
        let id = makeID()
        notes[id] = Note(id: id, model: modelName, deck: deck, fields: fields, tags: tags, cards: cardsFor(fields: fields))
        return id
    }

    func updateNoteFields(_ noteID: Int, fields: [String: String]) async throws {
        try check()
        guard notes[noteID] != nil else { throw AnkiSyncError.anki("note was not found: \(noteID)") }
        writes += 1
        notes[noteID]!.fields.merge(fields) { $1 }
        // Anki generates a card whose template now renders (it never deletes cards by itself).
        if !(notes[noteID]!.fields["Reverse"] ?? "").isEmpty, notes[noteID]!.cards.count == 1 {
            notes[noteID]!.cards.append(Card(id: makeID()))
        }
    }

    func suspend(cards: [Int]) async throws {
        try check()
        writes += 1
        setQueue(-1, of: cards)
    }

    func unsuspend(cards: [Int]) async throws {
        try check()
        writes += 1
        setQueue(0, of: cards)
    }

    func addTags(notes ids: [Int], tags: [String]) async throws {
        try check()
        writes += 1
        for id in ids {
            guard let existing = notes[id]?.tags else { continue }
            notes[id]?.tags = existing + tags.filter { !existing.contains($0) }
        }
    }

    func removeTags(notes ids: [Int], tags: [String]) async throws {
        try check()
        writes += 1
        for id in ids { notes[id]?.tags.removeAll { tags.contains($0) } }
    }

    private func setQueue(_ queue: Int, of cardIDs: [Int]) {
        let wanted = Set(cardIDs)
        for id in notes.keys {
            for index in notes[id]!.cards.indices where wanted.contains(notes[id]!.cards[index].id) {
                notes[id]!.cards[index].queue = queue
            }
        }
    }
}
