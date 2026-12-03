import Foundation
import Testing
@testable import LanguageApe

/// Plain text ↔ Anki HTML, and the snapshot kept on each word.
struct AnkiNoteFormatTests {
    @Test func plainTextSurvivesARoundTrip() {
        for text in ["kaas", "Fish & chips <3", "two\nlines", "\"quoted\" 'single'", "één, café"] {
            let html = AnkiNoteFormat.html(fromPlainText: text)
            #expect(AnkiNoteFormat.plainText(fromHTML: html) == text, "\(text) → \(html)")
        }
        #expect(AnkiNoteFormat.html(fromPlainText: "a < b\nc") == "a &lt; b<br>c")
    }

    @Test func editorMarkupIsNotAnEdit() {
        #expect(AnkiNoteFormat.plainText(fromHTML: "<div>big market</div>") == "big market")
        #expect(AnkiNoteFormat.plainText(fromHTML: "<div>one</div><div>two</div>") == "one\ntwo")
        #expect(AnkiNoteFormat.plainText(fromHTML: "cheese&nbsp;") == "cheese")
        #expect(AnkiNoteFormat.plainText(fromHTML: "<b>Bold</b> <i>and</i> <span style=\"x\">plain</span>")
                == "Bold and plain")
        #expect(AnkiNoteFormat.plainText(fromHTML: "one<br />two<BR>three") == "one\ntwo\nthree")
        #expect(AnkiNoteFormat.plainText(fromHTML: "caf&#233; &#x1F600; &amp;&lt;") == "café 😀 &<")
        #expect(AnkiNoteFormat.plainText(fromHTML: "AT&T & co;") == "AT&T & co;")
    }

    @Test func contextBoldsTheSavedTermInAnyForm() {
        let saved = SavedTerm(term: "liep", lemma: "lopen", context: "Hij liep naar de markt.")
        #expect(AnkiNoteFormat.contextHTML(of: saved) == "Hij <b>liep</b> naar de markt.")

        let fields = AnkiNoteFormat.fields(term: "liep", translation: "walked", dictionaryForm: "lopen",
                                           context: saved.context, note: "", storyTitle: nil,
                                           wantsReverse: false, id: UUID())
        let html = AnkiNoteFormat.html(for: fields, savedTerm: saved)
        #expect(html["Context"] == "Hij <b>liep</b> naar de markt.")
        // Bold is markup, not text: reading it back gives the plain sentence.
        #expect(AnkiNoteFormat.plainText(fromHTML: html["Context"]!) == saved.context)
    }

    @Test func fieldsHaveEveryNoteTypeField() {
        let id = UUID()
        let fields = AnkiNoteFormat.fields(term: " kaas ", translation: "cheese\r\n", dictionaryForm: nil,
                                           context: "", note: "", storyTitle: "Markt", wantsReverse: true, id: id)
        #expect(Set(fields.keys) == Set(AnkiNoteFormat.Field.allCases))
        #expect(fields[.term] == "kaas")
        #expect(fields[.translation] == "cheese")
        #expect(fields[.reverse] == "y")
        #expect(fields[.story] == "Markt")
        #expect(fields[.id] == id.uuidString)

        let fromAnki = AnkiNoteFormat.fields(fromHTML: ["Term": "<div>kaas</div>", "Unknown": "x"])
        #expect(fromAnki[.term] == "kaas")
        #expect(fromAnki[.translation] == "")
    }

    @Test func snapshotRoundTrips() {
        let fields: AnkiNoteFormat.Fields = [.term: "kaas", .translation: "cheese \"Gouda\"", .note: ""]
        let json = AnkiNoteFormat.encodeSnapshot(fields)
        #expect(AnkiNoteFormat.decodeSnapshot(json) == fields)
        #expect(AnkiNoteFormat.decodeSnapshot("") == nil)
        #expect(AnkiNoteFormat.decodeSnapshot("not json") == nil)
    }

    @Test func noteTypeTermFirstAndIDLast() {
        let names = AnkiNoteFormat.Field.allCases.map(\.rawValue)
        #expect(names.first == "Term")
        #expect(names.last == "LanguageApeID")
        #expect(AnkiNoteFormat.searchQuery == "\"note:Language Ape (Dutch)\"")
        // The production card only exists when Reverse is filled in.
        let production = AnkiNoteFormat.cardTemplates.first { $0.name == "Production" }
        #expect(production?.front.hasPrefix("{{#Reverse}}") == true)
    }

    @Test func onlyUneditedEarlierTemplatesAreUpgraded() throws {
        let current = AnkiNoteFormat.cardTemplates
        let v1 = try #require(AnkiNoteFormat.earlierCardTemplates.first)
        #expect(!AnkiNoteFormat.shouldUpgradeTemplates(current))
        #expect(!AnkiNoteFormat.shouldUpgradeTemplates(current.reversed()), "order doesn't matter")
        #expect(AnkiNoteFormat.shouldUpgradeTemplates(v1))

        var edited = v1
        edited[0] = AnkiNoteFormat.CardTemplate(name: edited[0].name, front: edited[0].front + "<br>mine",
                                                back: edited[0].back)
        #expect(!AnkiNoteFormat.shouldUpgradeTemplates(edited), "the learner's own templates stay")
        #expect(!AnkiNoteFormat.shouldUpgradeTemplates([]))
    }

    @Test func recognitionCardNoLongerShowsTheStory() throws {
        let recognition = try #require(AnkiNoteFormat.cardTemplates.first { $0.name == "Recognition" })
        #expect(!recognition.back.contains("{{Story}}"))
        #expect(!recognition.front.contains("{{Story}}"))
    }

    @Test func connectRepliesAreUnwrapped() throws {
        #expect(try AnkiConnectClient.result(from: Data(#"{"result": 6, "error": null}"#.utf8)) as? Int == 6)
        #expect(try AnkiConnectClient.result(from: Data(#"{"result": null, "error": null}"#.utf8)) == nil)
        #expect(throws: AnkiSyncError.anki("model was not found")) {
            try AnkiConnectClient.result(from: Data(#"{"result": null, "error": "model was not found"}"#.utf8))
        }
        #expect(throws: AnkiSyncError.unauthorized) {
            try AnkiConnectClient.result(from: Data(#"{"result": null, "error": "valid api key must be provided"}"#.utf8))
        }
    }
}
