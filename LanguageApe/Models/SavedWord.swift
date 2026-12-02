import Foundation
import SwiftData

@Model
final class SavedWord {
    /// `languageCode:lowercased term` so the same term can't be saved twice per language.
    @Attribute(.unique) var key: String = ""
    var term: String = ""
    var translation: String = ""
    var languageCode: String = StudyLanguage.spanish.code
    var context: String = ""
    var storyID: UUID?
    var createdAt: Date = Date.now
    /// Dictionary form of each word of `term`, space-separated ("comió" → "comer"), worked out in
    /// `context` when saved. Empty for words saved before lemmas existed; see `savedTerm`.
    var lemma: String = ""
    /// The learner's own note about the word.
    var note: String = ""

    init(term: String, translation: String, language: StudyLanguage, context: String, storyID: UUID?) {
        self.key = SavedWord.makeKey(term: term, language: language)
        self.term = term
        self.translation = translation
        self.languageCode = language.code
        self.context = context
        self.storyID = storyID
        self.lemma = Lemmatizer.lemma(of: term, context: context, language: language)
    }

    var language: StudyLanguage { StudyLanguage(rawValue: languageCode) ?? .spanish }

    /// What the reader matches against page text. An empty `lemma` is worked out lazily from
    /// `term` and `context` by `Lemmatizer`.
    var savedTerm: SavedTerm { SavedTerm(term: term, lemma: lemma, context: context) }

    /// The dictionary form to show next to the term, when it differs from the term.
    var dictionaryForm: String? {
        let form = lemma.trimmingCharacters(in: .whitespaces)
        return form.isEmpty || form == term.lowercased() ? nil : form
    }

    static func makeKey(term: String, language: StudyLanguage) -> String {
        "\(language.code):\(normalize(term))"
    }

    static func normalize(_ term: String) -> String {
        term.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .lowercased()
    }

    /// Insert a new word, or update the existing one with the same key.
    @discardableResult
    static func upsert(term: String, translation: String, language: StudyLanguage,
                       context: String, storyID: UUID?, in modelContext: ModelContext) -> SavedWord {
        let key = makeKey(term: term, language: language)
        let descriptor = FetchDescriptor<SavedWord>(predicate: #Predicate { $0.key == key })
        if let existing = try? modelContext.fetch(descriptor).first {
            existing.translation = translation
            existing.context = context
            existing.storyID = storyID ?? existing.storyID
            existing.lemma = Lemmatizer.lemma(of: term, context: context, language: language)
            return existing
        }
        let word = SavedWord(term: term, translation: translation, language: language,
                             context: context, storyID: storyID)
        modelContext.insert(word)
        return word
    }
}
