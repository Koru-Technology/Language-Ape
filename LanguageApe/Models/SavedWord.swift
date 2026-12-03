import Foundation
import SwiftData

@Model
final class SavedWord {
    /// Tells duplicates apart deterministically (see `LibraryDeduplicator`).
    var id: UUID = UUID()
    /// `nl:lowercased term`. Not `.unique` (iCloud sync doesn't allow it): the same term saved on two
    /// devices syncs into two rows, which `LibraryDeduplicator` merges.
    var key: String = ""
    var term: String = ""
    var translation: String = ""
    /// Always "nl". Kept from when the app supported several languages, so existing libraries
    /// don't need a migration; the Study List only shows Dutch words.
    var languageCode: String = Dutch.code
    var context: String = ""
    var storyID: UUID?
    var createdAt: Date = Date.now
    /// Dictionary form of each word of `term`, space-separated ("liep" → "lopen"), worked out in
    /// `context` when saved. Empty for words saved before lemmas existed; see `savedTerm`.
    var lemma: String = ""
    /// The learner's own note about the word.
    var note: String = ""
    /// Where the word was saved: an index into the story's `sortedPages`, and the reader's paragraph
    /// on that page. Nil for words saved before locations were recorded; `SavedWordLocation` then
    /// finds the context sentence instead.
    var pageIndex: Int?
    var paragraphIndex: Int?
    /// The learner's own "Mark as Known" (true) or "Back to Learning" (false); nil follows Anki's
    /// review progress. See `isKnown(thresholdDays:)`.
    var knownOverride: Bool?
    /// The longest interval among the word's Anki cards, in days, as of the last Anki sync. Nil
    /// when the word isn't in Anki or hasn't been reviewed there.
    var ankiIntervalDays: Int?
    /// The word's Anki note fields as both sides last agreed, as JSON (`AnkiNoteFormat.Fields`):
    /// the base for merging edits made on either side. Empty when the word has never been synced.
    /// Written only by `AnkiSync`.
    var ankiSnapshot: String = ""

    init(term: String, translation: String, context: String, storyID: UUID?) {
        self.id = UUID()
        self.key = SavedWord.makeKey(term: term)
        self.term = term
        self.translation = translation
        self.languageCode = Dutch.code
        self.context = context
        self.storyID = storyID
        self.lemma = Lemmatizer.lemma(of: term, context: context)
    }

    /// What the reader matches against page text. An empty `lemma` is worked out lazily from
    /// `term` and `context` by `Lemmatizer`.
    var savedTerm: SavedTerm { SavedTerm(term: term, lemma: lemma, context: context) }

    /// The dictionary form to show next to the term, when it differs from the term.
    var dictionaryForm: String? {
        let form = lemma.trimmingCharacters(in: .whitespaces)
        return form.isEmpty || form == term.lowercased() ? nil : form
    }

    /// Whether the learner knows this word: their own choice if they made one, otherwise whether
    /// Anki's interval has reached `thresholdDays`. Known words aren't highlighted in the reader and
    /// count as understood.
    func isKnown(thresholdDays: Int) -> Bool {
        KnownWords.isKnown(override: knownOverride, intervalDays: ankiIntervalDays, thresholdDays: thresholdDays)
    }

    static func makeKey(term: String) -> String {
        "\(Dutch.code):\(normalize(term))"
    }

    static func normalize(_ term: String) -> String {
        term.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .lowercased()
    }

    /// Insert a new word, or update the existing one with the same key.
    @discardableResult
    static func upsert(term: String, translation: String, context: String, storyID: UUID?,
                       pageIndex: Int? = nil, paragraphIndex: Int? = nil,
                       in modelContext: ModelContext) -> SavedWord {
        let key = makeKey(term: term)
        let descriptor = FetchDescriptor<SavedWord>(predicate: #Predicate { $0.key == key })
        if let existing = try? modelContext.fetch(descriptor).first {
            existing.translation = translation
            existing.context = context
            existing.storyID = storyID ?? existing.storyID
            existing.lemma = Lemmatizer.lemma(of: term, context: context)
            if let pageIndex {
                existing.pageIndex = pageIndex
                existing.paragraphIndex = paragraphIndex
            }
            return existing
        }
        let word = SavedWord(term: term, translation: translation, context: context, storyID: storyID)
        word.pageIndex = pageIndex
        word.paragraphIndex = paragraphIndex
        modelContext.insert(word)
        return word
    }
}
