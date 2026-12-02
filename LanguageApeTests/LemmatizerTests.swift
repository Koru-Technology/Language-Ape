import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Saved words are recognised in every form: lemmas (Spanish), the Dutch stemmer, and the
/// reader's highlight matching built on them.
struct LemmatizerTests {
    // MARK: - Dutch stemmer

    nonisolated static let dutchFamilies: [[String]] = [
        ["lopen", "loop", "loopt", "liep", "liepen", "gelopen"],
        ["werken", "werk", "werkt", "werkte", "werkten", "gewerkt"],
        ["maken", "maak", "maakt", "maakte", "gemaakt"],
        ["zeggen", "zeg", "zegt", "zei", "gezegd"],
        ["geven", "geef", "geeft", "gaf", "gegeven"],
        ["lezen", "lees", "leest", "las", "gelezen"],
        ["wonen", "woon", "woont", "woonde", "woonden"],
        ["zijn", "ben", "bent", "is", "was", "waren", "geweest"],
        ["huis", "huizen"],
        ["kat", "katten"],
        ["hond", "honden"],
        ["groot", "grote"],
        ["mooi", "mooie"],
        ["tafel", "tafels"],
        ["auto", "auto's"],
        ["boos", "boze"],
        ["Ideeën", "ideeen"],
    ]

    @Test(arguments: dutchFamilies)
    func dutchFormsShareAKey(_ family: [String]) {
        let keys = Set(family.map(DutchStemmer.key))
        #expect(keys.count == 1, "\(family) → \(family.map(DutchStemmer.key))")
    }

    @Test func dutchFunctionWordsStayDistinct() {
        let words = ["de", "het", "een", "en", "in", "op", "dat", "die", "niet", "met", "naar", "huis", "hotel"]
        #expect(Set(words.map(DutchStemmer.key)).count == words.count, "\(words.map(DutchStemmer.key))")
    }

    @Test func dutchIrregularInfinitive() {
        #expect(DutchStemmer.infinitive(of: "Liep") == "lopen")
        #expect(DutchStemmer.infinitive(of: "kwamen") == "komen")
        #expect(DutchStemmer.infinitive(of: "fietst") == nil)
    }

    // MARK: - Saved term lemmas

    @Test func dutchSavedLemmaUsesIrregularTable() {
        #expect(Lemmatizer.lemma(of: "liep", context: "Zij liep naar huis.", language: .dutch) == "lopen")
        #expect(Lemmatizer.lemma(of: "Naar huis", context: "", language: .dutch) == "naar huis")
    }

    @Test func spanishSavedLemmaComesFromContext() async throws {
        try await requireSpanishLemmas()
        #expect(Lemmatizer.lemma(of: "comió", context: "Ella comió manzanas ayer.", language: .spanish) == "comer")
        #expect(Lemmatizer.lemma(of: "manzanas", context: "Ella comió manzanas ayer.", language: .spanish) == "manzana")
    }

    @Test func japaneseKeepsSurfaceForms() {
        #expect(Lemmatizer.lemma(of: "公園", context: "公園を散歩します。", language: .japanese) == "公園")
        #expect(Lemmatizer.matchKey("食べ", language: .japanese) == "食べ")
    }

    @Test func upsertStoresLemmaAndUpdatesIt() throws {
        let container = try ModelContainer.languageApe(inMemory: true)
        let word = SavedWord.upsert(term: "liep", translation: "walked", language: .dutch,
                                    context: "Zij liep naar huis.", storyID: nil, in: container.mainContext)
        #expect(word.lemma == "lopen")
        #expect(word.dictionaryForm == "lopen")
        #expect(word.savedTerm == SavedTerm(term: "liep", lemma: "lopen", context: "Zij liep naar huis."))

        let plain = SavedWord.upsert(term: "fiets", translation: "bike", language: .dutch,
                                     context: "Mijn fiets is rood.", storyID: nil, in: container.mainContext)
        #expect(plain.lemma == "fiets")
        #expect(plain.dictionaryForm == nil)
    }

    // MARK: - Highlighting on a page

    private func highlighted(_ page: ReaderPage, _ terms: [SavedTerm]) -> [String] {
        page.tokenIndices(matching: terms).sorted()
            .map { page.tokens[$0] }
            .filter(\.isWord)
            .map(\.text)
    }

    @Test func savedDutchInfinitiveHighlightsInflectedForms() {
        let page = ReaderPage(paragraphs: ["Hij loopt naar huis. Gisteren liep hij snel. Lopen is gezond."],
                              language: .dutch)
        let terms = [SavedTerm(term: "lopen", lemma: "lopen", context: "")]
        #expect(highlighted(page, terms) == ["loopt", "liep", "Lopen"])
    }

    @Test func legacySavedWordWithoutLemmaStillMatchesForms() {
        let page = ReaderPage(paragraphs: ["Hij loopt naar huis."], language: .dutch)
        let legacy = SavedTerm(term: "liep", lemma: "", context: "Zij liep snel.")
        #expect(highlighted(page, [legacy]) == ["loopt"])
    }

    @Test func dutchPhraseMatchesByLemmaSequence() {
        let page = ReaderPage(paragraphs: ["Elke dag loopt hij naar huis. Hij loopt naar school."],
                              language: .dutch)
        let phrase = SavedTerm(term: "loopt naar school", lemma: "", context: "")
        let liepNaarHuis = SavedTerm(term: "liep naar huis", lemma: "", context: "Zij liep naar huis.")
        #expect(highlighted(page, [phrase]) == ["loopt", "naar", "school"])
        // "loopt hij naar huis" has a word in between, so it isn't the phrase.
        #expect(highlighted(page, [liepNaarHuis]).isEmpty)
    }

    @Test func phraseMatchesDoNotCrossParagraphs() {
        let page = ReaderPage(paragraphs: ["Hij loopt", "naar huis."], language: .dutch)
        let phrase = SavedTerm(term: "liep naar", lemma: "lopen naar", context: "")
        #expect(highlighted(page, [phrase]).isEmpty)
    }

    @Test func spanishInfinitiveHighlightsConjugations() async throws {
        try await requireSpanishLemmas()
        let page = ReaderPage(paragraphs: ["Ella comió manzanas. Vamos a comer juntos."], language: .spanish)
        let words = highlighted(page, [SavedTerm(term: "comer", lemma: "comer", context: "")])
        #expect(words.contains("comió"))
        #expect(words.contains("comer"))
        #expect(!words.contains("manzanas"))
    }

    @Test func surfaceMatchingStillRespectsWordBoundaries() {
        let page = ReaderPage(paragraphs: ["El hotel es nuevo."], language: .spanish)
        #expect(highlighted(page, ["el"]) == ["El"])
    }

    @Test func japaneseSurfaceMatch() {
        let page = ReaderPage(paragraphs: ["毎朝、私は近くの公園を散歩します。公園には桜があります。"], language: .japanese)
        #expect(highlighted(page, ["公園"]) == ["公園", "公園"])
    }

    @Test func noSavedTermsSkipsLemmaWork() {
        let page = ReaderPage(paragraphs: ["Hij loopt naar huis."], language: .dutch)
        #expect(page.tokenIndices(matching: []).isEmpty)
    }

    // MARK: - Performance

    @Test(arguments: [StudyLanguage.spanish, .dutch])
    func largePageHighlightsQuickly(language: StudyLanguage) {
        let sentence = language == .spanish
            ? "Cada sábado por la mañana, María va al mercado con su abuela y compran tomates rojos. "
            : "Elke zaterdag loopt Pieter met zijn zus naar de markt en ze kopen verse tomaten. "
        let text = String(repeating: sentence, count: 140)   // ~2,100 words
        let terms = (0..<200).map { SavedTerm(term: "palabra\($0)", lemma: "", context: "") }
            + [SavedTerm(term: language == .spanish ? "comprar" : "kopen", lemma: "", context: ""),
               SavedTerm(term: language == .spanish ? "mercado" : "markt", lemma: "", context: "")]
        // Warm up the tagger model once, as the app does on its first page.
        _ = ReaderPage(paragraphs: ["Hola mundo."], language: language).tokenIndices(matching: ["hola"])

        let clock = ContinuousClock()
        var matched = Set<Int>()
        let elapsed = clock.measure {
            let page = ReaderPage(paragraphs: [text], language: language)
            matched = page.tokenIndices(matching: terms)
        }
        #expect(!matched.isEmpty)
        // A page build plus highlighting runs on the main actor; keep it well under a frame budget
        // of a few frames, even in an unoptimized Debug build.
        #expect(elapsed < .milliseconds(250), "Took \(elapsed)")
    }

    // MARK: - Helpers

    /// Spanish lemmas need the tagger's downloadable model; skip when it isn't available.
    private func requireSpanishLemmas() async throws {
        if Lemmatizer.taggedLemmas(in: "comió", language: .spanish).isEmpty {
            #if targetEnvironment(simulator)
            // The Simulator never finishes this download; don't wait for it.
            try Test.cancel("The Spanish lemma model can't be downloaded in the Simulator.")
            #else
            await Lemmatizer.prepare(.spanish)
            #endif
        }
        if Lemmatizer.taggedLemmas(in: "comió", language: .spanish).isEmpty {
            try Test.cancel("The Spanish lemma model isn't available on this device.")
        }
    }
}
