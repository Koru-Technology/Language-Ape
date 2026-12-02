import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// A small lexicon with the ambiguities the lemmatizer has to handle.
nonisolated enum LemmaFixture {
    static func entry(_ id: Int, _ lemma: String, _ pos: PartOfSpeech, _ frequency: Double) -> LexiconEntry {
        LexiconEntry(id: id, lemma: lemma, pos: pos, frequency: frequency, wiktionaryTitle: lemma)
    }

    static let lexicon = InMemoryLexicon(
        entries: [
            entry(1, "lopen", .verb, 5.7),
            entry(2, "huis", .noun, 5.9),
            entry(3, "huizen", .verb, 4.0),
            entry(4, "molen", .noun, 3.5),
            entry(5, "regel", .noun, 5.3),
            entry(6, "regelen", .verb, 4.8),
            entry(7, "kussen", .verb, 5.1),
            entry(8, "kus", .noun, 4.9),
            entry(9, "kussen", .noun, 4.6),
            entry(10, "meid", .noun, 5.8),
            entry(11, "meisje", .noun, 5.6),
            entry(12, "geven", .verb, 6.0),
            entry(13, "komen", .verb, 6.2),
            entry(14, "naar", .prep, 6.5),
            entry(15, "belasting", .noun, 4.5),
            entry(16, "fietsen", .verb, 4.4),
            entry(17, "fiets", .noun, 4.8),
            entry(18, "school", .noun, 5.2),
            entry(19, "zijn", .verb, 7.6),
            entry(20, "hij", .pron, 7.0),
            entry(21, "het", .det, 7.5),
            entry(22, "de", .det, 7.7),
        ],
        forms: [
            ("loop", 1, "present 1sg"), ("loopt", 1, "present 3sg"), ("liep", 1, "past singular"),
            ("liepen", 1, "past plural"), ("gelopen", 1, "past participle"), ("lopen", 1, "infinitive"),
            ("huizen", 2, "plural"), ("huisje", 2, "diminutive"), ("huizen", 3, "infinitive"),
            ("molens", 4, "plural"),
            ("regels", 5, "plural"), ("regel", 6, "present 1sg"), ("regelt", 6, "present 3sg"),
            ("regelen", 6, "infinitive"),
            ("kussen", 7, "infinitive"), ("kust", 7, "present 3sg"), ("kussen", 8, "plural"),
            ("meisje", 10, "diminutive"), ("meisjes", 10, "diminutive plural"), ("meisjes", 11, "plural"),
            ("gaf", 12, "past singular"), ("kwamen", 13, "past plural"),
            ("belastingen", 15, "plural"), ("fietst", 16, "present 3sg"), ("fietsen", 17, "plural"),
            ("is", 19, "present 3sg"), ("was", 19, "past singular"),
        ],
        rules: [("ende", "en", .verb), ("de", "", .verb), ("tjes", "", .noun)])
}

/// Saved words are recognised in every form: dictionary forms from the lexicon, and the reader's
/// highlight matching built on them.
struct LemmatizerTests {
    let lexicon = LemmaFixture.lexicon

    private func lemma(_ word: String, _ cue: Lemmatizer.Cue = .none) -> String? {
        Lemmatizer.lemmaCandidates(of: word, cue: cue, lexicon: lexicon).first
    }

    // MARK: - Choosing a lemma

    @Test func inflectedFormsMapToTheirLemma() {
        #expect(lemma("liep") == "lopen")
        #expect(lemma("Gelopen") == "lopen")
        #expect(lemma("molens") == "molen")
        #expect(lemma("kwamen") == "komen")
        #expect(lemma("lopen") == "lopen")
    }

    @Test func candidatesAreRankedByFrequency() {
        // "huizen": the plural of the noun "huis" (more frequent) or the verb "huizen".
        #expect(Lemmatizer.lemmaCandidates(of: "huizen", lexicon: lexicon) == ["huis", "huizen"])
        #expect(Lemmatizer.lemmaCandidates(of: "kussen", lexicon: lexicon) == ["kussen", "kus"])
    }

    @Test func diminutiveReadingLosesToALexicalizedWord() {
        // "meisje" is listed as a diminutive of "meid" (more frequent), but it's a word of its own.
        #expect(lemma("meisjes") == "meisje")
        #expect(lemma("huisje") == "huis")   // no other reading: the diminutive's base
    }

    @Test func articleBeforeAWordPrefersTheNoun() {
        #expect(lemma("regel") == "regel")   // the noun is more frequent anyway
        // After "het", the singular noun "kussen" (pillow), not the plural of "kus" or the verb.
        #expect(Lemmatizer.rank(lexicon.analyses(of: "kussen"), cue: .singularNoun).first?.entry.id == 9)
        // After "de", any noun reading.
        #expect(Lemmatizer.rank(lexicon.analyses(of: "kussen"), cue: .noun).first?.entry.pos == .noun)
    }

    @Test func teOrModalPrefersTheInfinitive() {
        #expect(Lemmatizer.rank(lexicon.analyses(of: "kussen"), cue: .infinitive).first?.entry.id == 7)
        let tokens = Tokenizer.tokenize("Hij wil het kussen. Te kussen!")
        let lemmas = Lemmatizer.lemmaCandidates(for: tokens, lexicon: lexicon).compactMap { $0?.first }
        #expect(lemmas == ["hij", "wil", "het", "kussen", "te", "kussen"])
    }

    @Test func cuesComeFromTheWordJustBefore() {
        #expect(Lemmatizer.cue(after: "de") == .noun)
        #expect(Lemmatizer.cue(after: "het") == .singularNoun)
        #expect(Lemmatizer.cue(after: "een") == .singularNoun)
        #expect(Lemmatizer.cue(after: "te") == .infinitive)
        #expect(Lemmatizer.cue(after: "moet") == .infinitive)
        #expect(Lemmatizer.cue(after: "huis") == .none)
        #expect(Lemmatizer.cue(after: nil) == .none)
    }

    @Test func punctuationEndsACue() {
        // In "Het kussen. Kussen is fijn." the second "Kussen" follows a full stop, not "het".
        let tokens = Tokenizer.tokenize("Het kussen. Kussen is fijn.")
        let words = Lemmatizer.lemmaCandidates(for: tokens, lexicon: lexicon).compactMap { $0 }
        #expect(Lemmatizer.rank(lexicon.analyses(of: "kussen"), cue: .singularNoun).first?.entry.lemma == words[1].first)
        #expect(words[2] == Lemmatizer.lemmaCandidates(of: "Kussen", lexicon: lexicon))
    }

    // MARK: - Unknown words

    @Test func suffixRuleIsUsedOnlyWhenItLandsOnAKnownLemma() {
        #expect(lemma("fietsende") == "fietsen")   // "ende" → "en", and "fietsen" is known
        #expect(lemma("blabbende") == "blabbende") // the rewrite gives no known lemma
    }

    @Test func unknownCompoundKeepsItsModifiersAndLemmatizesTheHead() {
        #expect(lemma("gemeentebelastingen") == "gemeentebelasting")
        #expect(lemma("Fabrieksmolens") == "fabrieksmolen")
    }

    @Test func unknownWordsAndNamesFallBackToLowercase() {
        #expect(lemma("Sanne") == "sanne")
        #expect(lemma("2026") == "2026")
        #expect(Lemmatizer.lemmaCandidates(of: "  ", lexicon: lexicon).isEmpty)
    }

    // MARK: - Saved term lemmas

    @Test func savedLemmaIsWorkedOutInContext() {
        #expect(Lemmatizer.lemma(of: "gaf", context: "Hij gaf haar een boek.", lexicon: lexicon) == "geven")
        #expect(Lemmatizer.lemma(of: "kwamen", context: "Ze kwamen te laat.", lexicon: lexicon) == "komen")
        #expect(Lemmatizer.lemma(of: "Naar huis", context: "", lexicon: lexicon) == "naar huis")
        // A term missing from the context is lemmatized on its own.
        #expect(Lemmatizer.lemma(of: "liep", context: "Iets anders.", lexicon: lexicon) == "lopen")
        #expect(Lemmatizer.lemma(of: "  ", context: "Zij liep.", lexicon: lexicon) == "")
    }

    @Test func storedLemmaIsUsedWhenTheLexiconKnowsIt() {
        let saved = SavedTerm(term: "liep", lemma: "lopen", context: "Zij liep.")
        #expect(Lemmatizer.matchKeys(for: saved, lexicon: lexicon) == ["lopen"])
    }

    @Test func legacySurfaceLemmaIsWorkedOutAgain() {
        // The old stemmer stored surface forms like "molens"; the lexicon says it's "molen".
        let legacy = SavedTerm(term: "molens", lemma: "molens", context: "De molens draaien.")
        #expect(Lemmatizer.matchKeys(for: legacy, lexicon: lexicon) == ["molen"])
        let empty = SavedTerm(term: "liepen", lemma: "", context: "")
        #expect(Lemmatizer.matchKeys(for: empty, lexicon: lexicon) == ["lopen"])
    }

    // MARK: - Highlighting on a page

    private func highlighted(_ text: [String], _ terms: [SavedTerm]) -> [String] {
        let page = ReaderPage(paragraphs: text, lexicon: lexicon)
        return page.tokenIndices(matching: terms).sorted()
            .map { page.tokens[$0] }
            .filter(\.isWord)
            .map(\.text)
    }

    @Test func savedInfinitiveHighlightsInflectedForms() {
        let words = highlighted(["Hij loopt naar huis. Gisteren liep hij snel. Lopen is gezond."],
                                [SavedTerm(term: "lopen", lemma: "lopen", context: "")])
        #expect(words == ["loopt", "liep", "Lopen"])
    }

    @Test func savedPluralHighlightsSingular() {
        let words = highlighted(["Het huis is groot. Die huizen zijn oud. De molens draaien."],
                                [SavedTerm(term: "huizen", lemma: "", context: "Die huizen zijn oud."),
                                 SavedTerm(term: "molen", lemma: "molen", context: "")])
        #expect(words == ["huis", "huizen", "molens"])
    }

    @Test func anyCandidateLemmaMatches() {
        // "huizen" can also be the verb "huizen", so a saved verb "huizen" still finds it.
        let words = highlighted(["Die huizen zijn oud."], [SavedTerm(term: "huizen", lemma: "huizen", context: "")])
        #expect(words == ["huizen"])
    }

    @Test func legacySavedWordWithoutLemmaStillMatchesForms() {
        let words = highlighted(["Hij loopt naar huis."],
                                [SavedTerm(term: "liep", lemma: "", context: "Zij liep snel.")])
        #expect(words == ["loopt"])
    }

    @Test func phraseMatchesByLemmaSequence() {
        let text = ["Elke dag loopt hij naar huis. Hij loopt naar school."]
        #expect(highlighted(text, [SavedTerm(term: "loopt naar school", lemma: "", context: "")])
            == ["loopt", "naar", "school"])
        // "loopt hij naar huis" has a word in between, so it isn't the phrase.
        #expect(highlighted(text, [SavedTerm(term: "liep naar huis", lemma: "", context: "Zij liep naar huis.")])
            .isEmpty)
    }

    @Test func phraseMatchesDoNotCrossParagraphs() {
        #expect(highlighted(["Hij loopt", "naar huis."],
                            [SavedTerm(term: "liep naar", lemma: "lopen naar", context: "")]).isEmpty)
    }

    @Test func surfaceMatchingStillRespectsWordBoundaries() {
        #expect(highlighted(["Het hotel is nieuw."], ["het"]) == ["Het"])
    }

    @Test func noSavedTermsSkipsLemmaWork() {
        let page = ReaderPage(paragraphs: ["Hij loopt naar huis."], lexicon: lexicon)
        #expect(page.tokenIndices(matching: []).isEmpty)
    }
}

/// The same behaviour against the bundled lexicon (skipped when it isn't in the app bundle).
struct BundledLexiconLemmaTests {
    nonisolated static let pairs: [(String, String)] = [
        ("molens", "molen"), ("liep", "lopen"), ("gelopen", "lopen"), ("huizen", "huis"),
        ("meisjes", "meisje"), ("kinderen", "kind"), ("kwamen", "komen"), ("gaf", "geven"),
        ("was", "zijn"), ("is", "zijn"), ("opgebeld", "opbellen"), ("brieven", "brief"),
        ("grote", "groot"), ("kocht", "kopen"),
    ]

    private func lexicon() throws -> SQLiteLexicon {
        guard let lexicon = SQLiteLexicon.bundled() else {
            try Test.cancel("lexicon.sqlite isn't in the app bundle.")
        }
        return lexicon
    }

    @Test(arguments: pairs)
    func formMapsToItsLemma(_ pair: (String, String)) throws {
        let lexicon = try lexicon()
        #expect(Lemmatizer.matchKey(pair.0, lexicon: lexicon) == pair.1)
    }

    @Test func contextChoosesTheReading() throws {
        let lexicon = try lexicon()
        #expect(Lemmatizer.lemma(of: "regels", context: "De regels zijn streng.", lexicon: lexicon) == "regel")
        #expect(Lemmatizer.lemma(of: "kussen", context: "Het kussen is zacht.", lexicon: lexicon) == "kussen")
    }

    @Test func upsertStoresTheLexiconLemma() throws {
        _ = try lexicon()
        let container = try ModelContainer.languageApe(inMemory: true)
        let word = SavedWord.upsert(term: "liep", translation: "walked",
                                    context: "Zij liep naar huis.", storyID: nil, in: container.mainContext)
        #expect(word.lemma == "lopen")
        #expect(word.dictionaryForm == "lopen")
        let plural = SavedWord.upsert(term: "molens", translation: "mills",
                                      context: "De molens draaien.", storyID: nil, in: container.mainContext)
        #expect(plural.lemma == "molen")
        let plain = SavedWord.upsert(term: "fiets", translation: "bike",
                                     context: "Mijn fiets is rood.", storyID: nil, in: container.mainContext)
        #expect(plain.lemma == "fiets")
        #expect(plain.dictionaryForm == nil)
    }

    @Test func savedMolenHighlightsMolens() throws {
        let lexicon = try lexicon()
        let page = ReaderPage(paragraphs: ["De molens draaien. Die molen is oud."], lexicon: lexicon)
        let words = page.tokenIndices(matching: [SavedTerm(term: "molen", lemma: "molen", context: "")])
            .sorted().map { page.tokens[$0].text }
        #expect(words == ["molens", "molen"])
    }

    /// A 2,000-word page with 200 saved words: building the page's lemmas and highlighting must
    /// stay well under 100 ms (measured in Debug; Release is faster).
    @Test func largePageHighlightsQuickly() throws {
        let lexicon = try lexicon()
        let sentence = "Elke zaterdag loopt Pieter met zijn zus naar de markt en ze kopen verse tomaten. "
            + "De verkoper geeft hun altijd een sinaasappel, maar vandaag liepen ze snel naar huis. "
        let text = String(repeating: sentence, count: 70)   // ~2,100 words
        let vocabulary = ["huis", "markt", "lopen", "kopen", "geven", "zus", "tomaat", "verkoper", "snel", "vandaag"]
        let terms = (0..<200).map { index -> SavedTerm in
            let word = index < vocabulary.count ? vocabulary[index] : "woord\(index)"
            return SavedTerm(term: word, lemma: word, context: "")
        }
        // Warm up the database connection and page cache once, as the app's first page does.
        _ = ReaderPage(paragraphs: ["Hallo wereld."], lexicon: lexicon).tokenIndices(matching: ["hallo"])

        let clock = ContinuousClock()
        var matched = Set<Int>()
        let elapsed = clock.measure {
            let page = ReaderPage(paragraphs: [text], lexicon: lexicon)
            matched = page.tokenIndices(matching: terms)
        }
        print("Large page (2,100 words, 200 saved words) highlighted in \(elapsed)")
        #expect(!matched.isEmpty)
        #expect(elapsed < .milliseconds(100), "Took \(elapsed)")
    }
}
