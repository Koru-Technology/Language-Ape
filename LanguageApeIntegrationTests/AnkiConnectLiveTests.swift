import Foundation
import Testing
@testable import LanguageApe

/// `AnkiConnectClient` against a real Anki with AnkiConnect, to check the JSON it sends and reads.
///
/// Opt-in, because it writes to the learner's collection: run with
/// `TEST_RUNNER_ANKI_LIVE_TEST=1 scripts/test integration --only LanguageApeIntegrationTests/AnkiConnectLiveTests`
/// with Anki open. It uses its own note type and deck ("Language Ape Test"), never the app's, and
/// deletes its notes and deck afterwards. AnkiConnect can't delete note types, so that one stays
/// (empty) for the next run. Skipped otherwise, and when Anki isn't open.
struct AnkiConnectLiveTests {
    static let name = "Language Ape Test"
    private let client = AnkiConnectClient()

    @Test func roundTripThroughRealAnki() async throws {
        guard ProcessInfo.processInfo.environment["ANKI_LIVE_TEST"] == "1" else {
            try Test.cancel("Set TEST_RUNNER_ANKI_LIVE_TEST=1 to run against a real Anki.")
        }
        let version: Int
        do {
            version = try await client.version()
        } catch AnkiSyncError.notRunning {
            try Test.cancel("Anki with AnkiConnect isn't running.")
        }
        #expect(version >= AnkiConnectClient.apiVersion)

        let fields = AnkiNoteFormat.Field.allCases.map(\.rawValue)
        let models = try await client.modelNames()
        if !models.contains(Self.name) {
            try await client.createModel(name: Self.name, fields: fields, css: AnkiNoteFormat.css,
                                         templates: AnkiNoteFormat.cardTemplates)
        }
        #expect(try await client.modelFieldNames(Self.name) == fields)
        // Anki keeps templates exactly as written, which `shouldUpgradeTemplates` relies on.
        try await client.updateModelTemplates(Self.name, templates: AnkiNoteFormat.earlierCardTemplates[0])
        #expect(Set(try await client.modelTemplates(Self.name)) == Set(AnkiNoteFormat.earlierCardTemplates[0]))
        try await client.updateModelTemplates(Self.name, templates: AnkiNoteFormat.cardTemplates)
        #expect(Set(try await client.modelTemplates(Self.name)) == Set(AnkiNoteFormat.cardTemplates))
        try await client.createDeck(Self.name)
        #expect(try await client.deckNames().contains(Self.name))

        let id = UUID()
        let saved = SavedTerm(term: "markt", lemma: "markt", context: "We gaan naar de markt.")
        let plain = AnkiNoteFormat.fields(term: "markt", translation: "market & fair", dictionaryForm: nil,
                                          context: saved.context, note: "two\nlines", storyTitle: "Test",
                                          wantsReverse: true, id: id)
        let noteID = try await client.addNote(deck: Self.name, modelName: Self.name,
                                              fields: AnkiNoteFormat.html(for: plain, savedTerm: saved),
                                              tags: [AnkiNoteFormat.tag])
        do {
            try await check(noteID: noteID, id: id, plain: plain)
        } catch {
            try? await Self.cleanUp(noteIDs: [noteID])
            throw error
        }
        try await Self.cleanUp(noteIDs: [noteID])
    }

    private func check(noteID: Int, id: UUID, plain: AnkiNoteFormat.Fields) async throws {
        #expect(try await client.findNotes(query: "\"note:\(Self.name)\" \"LanguageApeID:\(id.uuidString)\"") == [noteID])
        let info = try #require(try await client.notesInfo([noteID]).first)
        #expect(info.modelName == Self.name)
        #expect(info.tags == [AnkiNoteFormat.tag])
        #expect(info.cardIDs.count == 2, "Reverse is filled in, so there's a production card")
        #expect(AnkiNoteFormat.fields(fromHTML: info.fields) == plain)
        #expect(info.fields["Context"] == "We gaan naar de <b>markt</b>.")

        try await client.updateNoteFields(noteID, fields: ["Translation": "<div>marketplace</div>"])
        let updated = try #require(try await client.notesInfo([noteID]).first)
        #expect(AnkiNoteFormat.fields(fromHTML: updated.fields)[.translation] == "marketplace")

        try await client.suspend(cards: info.cardIDs)
        #expect(try await client.cardsInfo(info.cardIDs).allSatisfy { $0.queue == -1 && $0.noteID == noteID })
        try await client.unsuspend(cards: info.cardIDs)
        #expect(try await client.cardsInfo(info.cardIDs).allSatisfy { $0.queue != -1 && $0.interval == 0 })

        try await client.addTags(notes: [noteID], tags: [AnkiNoteFormat.removedTag])
        #expect(try await client.notesInfo([noteID]).first?.tags.contains(AnkiNoteFormat.removedTag) == true)
        try await client.removeTags(notes: [noteID], tags: [AnkiNoteFormat.removedTag])
        #expect(try await client.notesInfo([noteID]).first?.tags == [AnkiNoteFormat.tag])
    }

    /// Deletes the test's notes and deck (actions the app itself never uses).
    static func cleanUp(noteIDs: [Int]) async throws {
        for (action, params) in [("deleteNotes", ["notes": noteIDs] as [String: Any]),
                                 ("deleteDecks", ["decks": [name], "cardsToo": true])] {
            var request = URLRequest(url: URL(string: AnkiConnectClient.defaultAddress)!)
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "action": action, "version": AnkiConnectClient.apiVersion, "params": params])
            let (data, _) = try await URLSession.shared.data(for: request)
            _ = try AnkiConnectClient.result(from: data)
        }
    }
}
