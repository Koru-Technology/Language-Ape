import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// A small hand-built lexicon covering the cases the popover distinguishes.
private enum Fixture {
    static let huis = LexiconEntry(id: 1, lemma: "huis", pos: .noun, articles: [.het], plural: "huizen",
                                   diminutive: "huisje", gloss: "house", frequency: 5.5, wiktionaryTitle: "huis")
    static let markt = LexiconEntry(id: 2, lemma: "markt", pos: .noun, articles: [.de], plural: "markten",
                                    diminutive: "marktje", frequency: 4.8, wiktionaryTitle: "markt")
    static let schoolDe = LexiconEntry(id: 3, lemma: "school", pos: .noun, articles: [.de], plural: "scholen",
                                       gloss: "school", frequency: 5.0, wiktionaryTitle: "school")
    static let schoolHet = LexiconEntry(id: 4, lemma: "school", pos: .noun, articles: [.het], plural: "scholen",
                                        gloss: "shoal (of fish)", frequency: 2.0, wiktionaryTitle: "school")
    static let kussenVerb = LexiconEntry(id: 5, lemma: "kussen", pos: .verb, pastSingular: "kuste",
                                         pastParticiple: "gekust", frequency: 4.0, wiktionaryTitle: "kussen")
    static let kussenNoun = LexiconEntry(id: 6, lemma: "kussen", pos: .noun, articles: [.het], plural: "kussens",
                                         frequency: 3.5, wiktionaryTitle: "kussen")
    static let lopen = LexiconEntry(id: 7, lemma: "lopen", pos: .verb, auxiliaries: ["zijn", "hebben"],
                                    pastSingular: "liep", pastPlural: "liepen", pastParticiple: "gelopen",
                                    verbClass: "strong", frequency: 5.2, wiktionaryTitle: "lopen")
    static let opbellen = LexiconEntry(id: 8, lemma: "opbellen", pos: .verb, separableParticle: "op",
                                       baseVerb: "bellen", auxiliaries: ["hebben"], pastSingular: "belde",
                                       pastPlural: "belden", pastParticiple: "opgebeld", verbClass: "weak",
                                       frequency: 3.9, wiktionaryTitle: "opbellen")
    static let groot = LexiconEntry(id: 9, lemma: "groot", pos: .adj, frequency: 5.4, wiktionaryTitle: "groot")
    static let meisje = LexiconEntry(id: 10, lemma: "meisje", pos: .noun, articles: [.het], plural: "meisjes",
                                     frequency: 5.1, wiktionaryTitle: "meisje")
    static let vrijheid = LexiconEntry(id: 11, lemma: "vrijheid", pos: .noun, articles: [.de], plural: "vrijheden",
                                       frequency: 4.3, wiktionaryTitle: "vrijheid")
    static let schilderij = LexiconEntry(id: 12, lemma: "schilderij", pos: .noun, articles: [.het, .de],
                                         plural: "schilderijen", frequency: 4.0, wiktionaryTitle: "schilderij")
    static let belasting = LexiconEntry(id: 13, lemma: "belasting", pos: .noun, articles: [.de],
                                        plural: "belastingen", frequency: 4.4, wiktionaryTitle: "belasting")
    static let gemeente = LexiconEntry(id: 14, lemma: "gemeente", pos: .noun, articles: [.de],
                                       frequency: 4.5, wiktionaryTitle: "gemeente")
    static let museum = LexiconEntry(id: 15, lemma: "museum", pos: .noun, articles: [.het],
                                     frequency: 4.2, wiktionaryTitle: "museum")

    static let rules = [
        ArticleRule(id: "diminutive", pattern: "*je", article: .het, precision: 0.996, support: 9000,
                    description: "Diminutives (-je) are always het."),
        ArticleRule(id: "suffix-heid", pattern: "*heid", article: .de, precision: 0.97, support: 3000,
                    description: "Nouns ending in -heid are de."),
        ArticleRule(id: "suffix-ing", pattern: "*ing", article: .de, precision: 0.90, support: 5000,
                    description: "Nouns ending in -ing are usually de."),
        ArticleRule(id: "suffix-um", pattern: "*um", article: .de, precision: 0.96, support: 100,
                    description: "Deliberately wrong rule, for the agreement test."),
    ]

    static let teMakenHebben = Idiom(id: 1, phrase: "te maken hebben met", verbLemma: "hebben",
                                     words: ["te", "maken", "hebben", "met"], gloss: "to have to do with",
                                     frequency: 4, wiktionaryTitle: "te maken hebben met")

    static var lexicon: InMemoryLexicon {
        InMemoryLexicon(
            entries: [huis, markt, schoolDe, schoolHet, kussenVerb, kussenNoun, lopen, opbellen, groot,
                      meisje, vrijheid, schilderij, belasting, gemeente, museum],
            forms: [("huizen", 1, "plural"), ("huisje", 1, "diminutive"), ("markten", 2, "plural"),
                    ("liep", 7, "past singular"), ("gelopen", 7, "past participle"),
                    ("opgebeld", 8, "past participle"), ("grote", 9, "inflected")],
            articleRules: rules)
    }
}

struct WordInsightTests {
    private func builder(separable: SeparableVerbMatch? = nil, split: CompoundSplit? = nil,
                         idiom: IdiomMatch? = nil) -> WordInsightBuilder {
        WordInsightBuilder(lexicon: Fixture.lexicon,
                           detectSeparable: { _, _, _ in separable },
                           splitCompound: { _, _ in split },
                           detectIdiom: { _, _, _ in idiom })
    }

    private func insight(_ word: String, in text: String, builder: WordInsightBuilder? = nil,
                         occurrence: Int = 0) throws -> WordInsight? {
        let page = ReaderPage(paragraphs: [text])
        let matches = page.tokens.indices.filter {
            page.tokens[$0].isWord && page.tokens[$0].text.lowercased() == word.lowercased()
        }
        let index = try #require(matches.count > occurrence ? matches[occurrence] : nil)
        return (builder ?? self.builder()).insight(for: index...index, in: page)
    }

    // MARK: - Nouns

    @Test func nounShowsArticlePluralAndDiminutive() throws {
        let result = try #require(try insight("huis", in: "Het huis is groot."))
        #expect(result.entry?.lemma == "huis")
        #expect(result.articles == [.het])
        #expect(!result.articleIsGuess)
        #expect(result.nounParts == ["huis", "huizen", "huisje"])
        #expect(result.attributedEntry?.wiktionaryURL?.absoluteString == "https://en.wiktionary.org/wiki/huis#Dutch")
    }

    @Test func pluralFormShowsTheSingularEntry() throws {
        let result = try #require(try insight("huizen", in: "De huizen zijn oud."))
        #expect(result.entry?.lemma == "huis")
        #expect(result.features == "plural")
        #expect(result.articles == [.het])
    }

    @Test func determinerPicksTheMatchingHomograph() throws {
        let het = try #require(try insight("school", in: "Ik zag het school vissen."))
        #expect(het.entry?.id == Fixture.schoolHet.id)
        let de = try #require(try insight("school", in: "Ik ga naar de school."))
        #expect(de.entry?.id == Fixture.schoolDe.id)
        let none = try #require(try insight("school", in: "School is leuk."))
        #expect(none.entry?.id == Fixture.schoolDe.id, "Without a determiner, the most frequent entry wins")
    }

    @Test func determinerPrefersNounOverMoreFrequentVerb() throws {
        let noun = try #require(try insight("kussen", in: "Ik koop een kussen."))
        #expect(noun.entry?.pos == .noun)
        let verb = try #require(try insight("kussen", in: "Ze willen kussen."))
        #expect(verb.entry?.pos == .verb)
    }

    @Test func determinerAcrossSentencePunctuationIsIgnored() throws {
        let result = try #require(try insight("kussen", in: "Ik zie het. Kussen is fijn."))
        #expect(result.entry?.pos == .verb)
    }

    @Test func nounWithoutArticleStillShowsItsForms() throws {
        let data = LexiconEntry(id: 99, lemma: "data", pos: .noun, plural: "data's", frequency: 4,
                                wiktionaryTitle: "data")
        let lexicon = InMemoryLexicon(entries: [data])
        let builder = WordInsightBuilder(lexicon: lexicon, detectSeparable: { _, _, _ in nil },
                                         splitCompound: { _, _ in nil })
        let page = ReaderPage(paragraphs: ["Veel data."])
        let index = try #require(page.tokens.firstIndex { $0.text == "data" })
        let result = try #require(builder.insight(for: index...index, in: page))
        #expect(result.articles.isEmpty)
        #expect(result.nounParts == ["data", "data's"])
        #expect(result.hint == nil)
    }

    @Test func doubletKeepsPreferredArticleFirst() throws {
        let result = try #require(try insight("schilderij", in: "Een mooi schilderij."))
        #expect(result.articles == [.het, .de])
    }

    // MARK: - Verbs

    @Test func strongVerbShowsPrincipalPartsAndAuxiliary() throws {
        let result = try #require(try insight("liep", in: "Hij liep naar huis."))
        #expect(result.entry?.lemma == "lopen")
        #expect(result.verbParts == ["lopen", "liep", "gelopen", "zijn"])
        #expect(result.articles.isEmpty)
    }

    @Test func joinedSeparableFormShowsSeparatedPast() throws {
        let result = try #require(try insight("opgebeld", in: "Ik heb haar opgebeld."))
        #expect(result.entry?.isSeparable == true)
        #expect(result.verbParts == ["opbellen", "belde op", "opgebeld", "hebben"])
        #expect(result.separableSuggestion == nil)
    }

    @Test(arguments: [("belde", "belde op"), ("opbelde", "belde op"), ("belde op", "belde op")])
    func separatedPastHandlesStoredShapes(stored: String, expected: String) {
        #expect(WordInsight.separatedPast(stored, particle: "op") == expected)
        #expect(WordInsight.separatedPast(stored, particle: nil) == stored)
    }

    private func separablePage() throws -> (ReaderPage, verb: Int, particle: Int) {
        let page = ReaderPage(paragraphs: ["Ik bel haar morgen op."])
        let verb = try #require(page.tokens.firstIndex { $0.text == "bel" })
        let particle = try #require(page.tokens.firstIndex { $0.text == "op" })
        return (page, verb, particle)
    }

    @Test func confidentSplitSeparableVerbAppliesByDefault() throws {
        let (page, verb, particle) = try separablePage()
        let match = SeparableVerbMatch(entry: Fixture.opbellen, verbTokenIndex: verb, particleTokenIndex: particle)
        let result = try #require(builder(separable: match).insight(for: verb...verb, in: page))
        #expect(result.isSplitSeparable)
        #expect(result.reading == .separable)
        #expect(result.separableSuggestion == nil, "Applied, so nothing to suggest")
        #expect(result.separableToggleText == "Showing opbellen · Show bel only")
        #expect(result.linkedTokens == [verb, particle])
        #expect(result.verbParts.first == "opbellen")
        #expect(result.attributedEntry?.lemma == "opbellen")
    }

    @Test func confidentMatchInWordReadingOffersTheWayBack() throws {
        let (page, verb, particle) = try separablePage()
        let match = SeparableVerbMatch(entry: Fixture.opbellen, verbTokenIndex: verb, particleTokenIndex: particle)
        var result = try #require(builder(separable: match).insight(for: verb...verb, in: page))
        result.reading = .word
        #expect(result.separableToggleText == "Show as opbellen")
        #expect(result.separableSuggestion == nil)
        #expect(result.linkedTokens.isEmpty)
    }

    @Test func lowConfidenceSplitIsOnlySuggested() throws {
        let (page, verb, particle) = try separablePage()
        let match = SeparableVerbMatch(entry: Fixture.opbellen, verbTokenIndex: verb, particleTokenIndex: particle,
                                       confidence: .suggestion)
        let result = try #require(builder(separable: match).insight(for: verb...verb, in: page))
        #expect(result.reading == .word)
        #expect(result.separableSuggestion == "bel … op → opbellen?")
        #expect(result.separableToggleText == nil)
        #expect(result.linkedTokens.isEmpty)
    }

    // MARK: - Idioms

    private func idiomPage() throws -> (ReaderPage, IdiomMatch, heeft: Int) {
        let page = ReaderPage(paragraphs: ["Dat heeft niets te maken met het weer."])
        let indices = try ["heeft", "te", "maken", "met"].map { word in
            try #require(page.tokens.firstIndex { $0.text == word })
        }
        return (page, IdiomMatch(idiom: Fixture.teMakenHebben, tokenIndices: indices), indices[0])
    }

    @Test func idiomAroundTheWordIsOffered() throws {
        let (page, match, heeft) = try idiomPage()
        let result = try #require(builder(idiom: match).insight(for: heeft...heeft, in: page))
        #expect(result.idiom == match)
        #expect(result.reading == .word, "Idioms are offered, not applied")
        #expect(result.idiomLineText == "Idiom: te maken hebben met — to have to do with")
        var idiomReading = result
        idiomReading.reading = .idiom
        #expect(idiomReading.idiomLineText == "Show heeft only")
        #expect(idiomReading.linkedTokens == Set(match.tokenIndices))
        #expect(idiomReading.attributionURL?.absoluteString == "https://en.wiktionary.org/wiki/te%20maken%20hebben%20met#Dutch"
                || idiomReading.attributionURL?.absoluteString == "https://en.wiktionary.org/wiki/te_maken_hebben_met#Dutch")
    }

    @Test func multiWordSelectionGetsOnlyTheIdiom() throws {
        let (page, match, _) = try idiomPage()
        let te = try #require(page.tokens.firstIndex { $0.text == "te" })
        let met = try #require(page.tokens.firstIndex { $0.text == "met" })
        let result = try #require(builder(idiom: match).insight(for: te...met, in: page))
        #expect(result.word == "te maken met")
        #expect(result.entry == nil && result.verbParts.isEmpty && result.nounParts.isEmpty, "No grammar line")
        #expect(result.idiomLineText == "Idiom: te maken hebben met — to have to do with")
        var idiomReading = result
        idiomReading.reading = .idiom
        #expect(idiomReading.idiomLineText == "Show “te maken met” only")
    }

    @Test func multiWordSelectionWithoutIdiomHasNoInsight() throws {
        let page = ReaderPage(paragraphs: ["Het huis is groot."])
        #expect(builder().insight(for: 0...2, in: page) == nil)
    }

    @Test func curatedIdiomHasNoWiktionaryAttribution() throws {
        let (page, match, heeft) = try idiomPage()
        var curated = match
        curated.idiom.wiktionaryTitle = ""
        var result = try #require(builder(idiom: curated).insight(for: heeft...heeft, in: page))
        result.reading = .idiom
        #expect(result.attributionURL == nil)
    }

    @Test func idiomOutsideTheTappedWordIsIgnored() throws {
        let (page, match, _) = try idiomPage()
        let weer = try #require(page.tokens.firstIndex { $0.text == "weer" })
        let lexicon = InMemoryLexicon(entries: [LexiconEntry(id: 50, lemma: "weer", pos: .noun, articles: [.het],
                                                             frequency: 5, wiktionaryTitle: "weer")])
        let builder = WordInsightBuilder(lexicon: lexicon, detectSeparable: { _, _, _ in nil },
                                         splitCompound: { _, _ in nil }, detectIdiom: { _, _, _ in match })
        let result = try #require(builder.insight(for: weer...weer, in: page))
        #expect(result.idiom == nil)
    }

    @Test func idiomExplainingASeparableVerbWins() throws {
        // "Het liet te wensen over": the idiom te wensen overlaten covers the verb and particle.
        let page = ReaderPage(paragraphs: ["Het liet te wensen over."])
        let liet = try #require(page.tokens.firstIndex { $0.text == "liet" })
        let over = try #require(page.tokens.firstIndex { $0.text == "over" })
        let te = try #require(page.tokens.firstIndex { $0.text == "te" })
        let wensen = try #require(page.tokens.firstIndex { $0.text == "wensen" })
        let overlaten = LexiconEntry(id: 70, lemma: "overlaten", pos: .verb, separableParticle: "over",
                                     baseVerb: "laten", frequency: 3, wiktionaryTitle: "overlaten")
        let idiom = Idiom(id: 2, phrase: "te wensen overlaten", verbLemma: "overlaten",
                          words: ["te", "wensen", "overlaten"], gloss: "to leave something to be desired",
                          wiktionaryTitle: "te wensen overlaten")
        let builder = builder(separable: SeparableVerbMatch(entry: overlaten, verbTokenIndex: liet, particleTokenIndex: over),
                              idiom: IdiomMatch(idiom: idiom, tokenIndices: [liet, te, wensen, over]))
        let result = try #require(builder.insight(for: liet...liet, in: page))
        #expect(result.idiomExplainsSeparable)
        #expect(result.reading == .word, "The separable verb the idiom explains is not applied")
        #expect(result.separableSuggestion == nil && result.separableToggleText == nil)
        #expect(result.idiomLineText?.hasPrefix("Idiom: te wensen overlaten") == true)
    }

    // MARK: - Compounds and other words

    @Test func unknownCompoundInheritsHeadArticleAsGuess() throws {
        let split = CompoundSplit(parts: ["gemeente", "belasting"], linkers: [""],
                                  partEntries: [Fixture.gemeente, Fixture.belasting])
        let result = try #require(try insight("gemeentebelasting", in: "De gemeentebelasting is hoog.",
                                              builder: builder(split: split)))
        #expect(result.entry == nil)
        #expect(result.articles == [.de])
        #expect(result.articleIsGuess)
        #expect(result.compoundText == "gemeente + belasting")
        #expect(result.attributedEntry?.lemma == "belasting")
    }

    @Test func singlePartSplitIsIgnored() throws {
        let split = CompoundSplit(parts: ["xyz"], linkers: [], partEntries: [nil])
        #expect(try insight("xyz", in: "Een xyz.", builder: builder(split: split)) == nil)
    }

    @Test func inflectedAdjectiveShowsItsLemma() throws {
        let result = try #require(try insight("grote", in: "Een grote markt."))
        #expect(result.lemmaNote == "groot")
        #expect(result.nounParts.isEmpty && result.verbParts.isEmpty)
    }

    @Test func selectionsThatAreNotOneWordHaveNoInsight() throws {
        let page = ReaderPage(paragraphs: ["Het huis is groot."])
        let builder = builder()
        #expect(builder.insight(for: 0...2, in: page) == nil, "Multi-token selection")
        let space = try #require(page.tokens.firstIndex { !$0.isWord })
        #expect(builder.insight(for: space...space, in: page) == nil)
        #expect(try insight("is", in: "Het huis is groot.") == nil, "Unknown word")
    }

    // MARK: - Hints

    @Test func preciseRuleBecomesHint() throws {
        let diminutive = try #require(try insight("meisje", in: "Het meisje lacht."))
        #expect(diminutive.hint?.id == "diminutive")
        let heid = try #require(try insight("vrijheid", in: "De vrijheid."))
        #expect(heid.hint?.id == "suffix-heid")
    }

    @Test func impreciseOrContradictedRulesAreNotShown() {
        #expect(WordInsightBuilder.hint(for: "regering", articles: [.de], rules: Fixture.rules) == nil,
                "-ing is below 95%")
        #expect(WordInsightBuilder.hint(for: "museum", articles: [.het], rules: Fixture.rules) == nil,
                "A rule that contradicts the word's article is hidden")
    }

    @Test func mostSpecificRuleWins() {
        let rules = Fixture.rules + [ArticleRule(id: "suffix-tje", pattern: "*tje", article: .het, precision: 0.999,
                                                 support: 10, description: "")]
        #expect(WordInsightBuilder.hint(for: "kopje", articles: [.het], rules: rules)?.id == "diminutive")
        #expect(WordInsightBuilder.hint(for: "katje", articles: [.het], rules: rules)?.id == "suffix-tje")
    }

    @Test func hintWordingDependsOnPrecision() {
        #expect(WordInsightBuilder.hintText(for: Fixture.rules[0]) == "Diminutives (-je) are always het.")
        #expect(WordInsightBuilder.hintText(for: Fixture.rules[1]) == "Nouns ending in -heid are usually de.")
        let prefix = ArticleRule(id: "prefix-ge", pattern: "ge*", article: .het, precision: 0.995, support: 50,
                                 description: "")
        #expect(WordInsightBuilder.hintText(for: prefix) == "Nouns starting with ge- are always het.")
    }

    @Test func ruleGlobMatching() {
        let suffix = ArticleRule(id: "a", pattern: "*heid", article: .de, precision: 1, support: 1, description: "")
        let prefix = ArticleRule(id: "b", pattern: "ge*", article: .het, precision: 1, support: 1, description: "")
        #expect(suffix.matches("Vrijheid") && !suffix.matches("heiden"))
        #expect(prefix.matches("gebouw") && !prefix.matches("bergen"))
    }
}

/// The insight on the reader's card, and accepting a separable-verb suggestion.
struct ReaderInsightTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
    }

    private func makeModel(_ text: String, separable: SeparableVerbMatch.Confidence? = nil, idiom: Bool = false,
                           translator: FakeTranslator = FakeTranslator()) throws -> ReaderModel {
        let story = Story(title: "Verhaal")
        context.insert(story)
        story.appendPage(text: text, imageData: nil)
        let model = ReaderModel(story: story, translator: translator)
        model.rebuildPage()
        let page = try #require(model.page)
        var detector: WordInsightBuilder.SeparableDetector = { _, _, _ in nil }
        if let separable {
            let verb = try #require(page.tokens.firstIndex { $0.text == "bel" })
            let particle = try #require(page.tokens.firstIndex { $0.text == "op" })
            let match = SeparableVerbMatch(entry: Fixture.opbellen, verbTokenIndex: verb, particleTokenIndex: particle,
                                           confidence: separable)
            detector = { index, _, _ in index == verb || index == particle ? match : nil }
        }
        var idiomFinder: WordInsightBuilder.IdiomFinder = { _, _, _ in nil }
        if idiom {
            let indices = try ["heeft", "te", "maken", "met"].map { word in
                try #require(page.tokens.firstIndex { $0.text == word })
            }
            let match = IdiomMatch(idiom: Fixture.teMakenHebben, tokenIndices: indices)
            idiomFinder = { range, _, _ in indices.contains(where: range.contains) ? match : nil }
        }
        model.insightBuilder = WordInsightBuilder(lexicon: Fixture.lexicon, detectSeparable: detector,
                                                  splitCompound: { _, _ in nil }, detectIdiom: idiomFinder)
        var frames: [Int: CGRect] = [:]
        for (k, index) in page.wordIndices.enumerated() {
            frames[index] = CGRect(x: CGFloat(k) * 60, y: 0, width: 50, height: 20)
        }
        model.frames.frames = frames
        return model
    }

    private func tap(_ word: String, in model: ReaderModel) throws {
        let page = try #require(model.page)
        let k = try #require(page.wordIndices.firstIndex { page.tokens[$0].text == word })
        model.tap(at: CGPoint(x: CGFloat(k) * 60 + 25, y: 10))
    }

    @Test func tappingAWordAttachesItsInsight() async throws {
        let model = try makeModel("Het huis is groot.")
        try tap("huis", in: model)
        #expect(model.card?.insight?.articles == [.het])
        await model.translationTask?.value
        #expect(model.card?.translation == "EN(huis)")
        #expect(model.card?.insight?.entry?.lemma == "huis", "The insight survives the translation")
    }

    @Test func confidentSeparableVerbIsAppliedOnTap() async throws {
        let model = try makeModel("Ik bel haar morgen op.", separable: .high)
        try tap("bel", in: model)
        #expect(model.card?.source == "opbellen")
        #expect(model.card?.usesSeparableVerb == true)
        #expect(model.linkedTokens.count == 2, "The particle is highlighted with the verb")
        await model.translationTask?.value
        #expect(model.card?.translation == "EN(opbellen)")
        #expect(model.card?.insight?.separableToggleText == "Showing opbellen · Show bel only")

        let card = try #require(model.card)
        model.toggleSave(card, in: context)
        let saved = try context.fetch(FetchDescriptor<SavedWord>())
        #expect(saved.map(\.term) == ["opbellen"])
        #expect(saved.first?.context == "Ik bel haar morgen op.")
    }

    @Test func toggleSwitchesBetweenVerbAndWordInPlace() async throws {
        let model = try makeModel("Ik bel haar morgen op.", separable: .high)
        try tap("bel", in: model)
        await model.translationTask?.value

        model.toggleSeparableReading()
        #expect(model.card?.source == "bel")
        #expect(model.card?.usesSeparableVerb == false)
        #expect(model.linkedTokens.isEmpty)
        await model.translationTask?.value
        #expect(model.card?.translation == "EN(bel)")
        #expect(model.card?.insight?.separableToggleText == "Show as opbellen")
        #expect(model.selection?.selectedText == "bel", "The selection itself doesn't change")

        let wordCard = try #require(model.card)
        model.toggleSave(wordCard, in: context)
        #expect(try context.fetch(FetchDescriptor<SavedWord>()).map(\.term) == ["bel"])

        model.toggleSeparableReading()
        #expect(model.card?.source == "opbellen")
        #expect(model.linkedTokens.count == 2)
        #expect(model.card?.translation == "EN(opbellen)", "Cached, so instant")
    }

    @Test func lowConfidenceSeparableVerbIsSuggestedThenToggles() async throws {
        let model = try makeModel("Ik bel haar morgen op.", separable: .suggestion)
        try tap("bel", in: model)
        #expect(model.card?.source == "bel")
        #expect(model.card?.insight?.separableSuggestion == "bel … op → opbellen?")
        #expect(model.linkedTokens.isEmpty, "Nothing is relabelled before the user accepts")
        await model.translationTask?.value

        model.acceptSeparableVerb()
        #expect(model.card?.source == "opbellen")
        #expect(model.linkedTokens.count == 2)
        #expect(model.card?.insight?.separableSuggestion == nil)
        #expect(model.card?.insight?.separableToggleText == "Showing opbellen · Show bel only")

        model.toggleSeparableReading()
        #expect(model.card?.source == "bel")
        #expect(model.card?.insight?.separableSuggestion == "bel … op → opbellen?")
    }

    @Test func retryKeepsTheCurrentReading() async throws {
        let model = try makeModel("Ik bel haar morgen op.", separable: .high)
        try tap("bel", in: model)
        await model.translationTask?.value
        model.retryTranslation()
        await model.translationTask?.value
        #expect(model.card?.source == "opbellen")

        model.toggleSeparableReading()
        model.retryTranslation()
        await model.translationTask?.value
        #expect(model.card?.source == "bel")
    }

    @Test func newSelectionResetsTheReading() async throws {
        let model = try makeModel("Ik bel haar morgen op.", separable: .high)
        try tap("bel", in: model)
        model.toggleSeparableReading()
        try tap("haar", in: model)
        #expect(model.linkedTokens.isEmpty)
        #expect(model.card?.usesSeparableVerb == false)

        try tap("bel", in: model)
        #expect(model.card?.source == "opbellen", "A fresh tap applies the verb again")
        model.closeCard()
        #expect(model.linkedTokens.isEmpty)
    }

    @Test func acceptWithoutSplitSuggestionDoesNothing() throws {
        let model = try makeModel("Het huis is groot.")
        try tap("huis", in: model)
        model.acceptSeparableVerb()
        model.toggleSeparableReading()
        model.toggleIdiomReading()
        #expect(model.card?.source == "huis")
        #expect(model.linkedTokens.isEmpty)
    }

    @Test func tappedIdiomWordShowsBothTranslationAndIdiomMeaning() async throws {
        let model = try makeModel("Dat heeft niets te maken met het weer.", idiom: true)
        try tap("maken", in: model)
        await model.translationTask?.value
        #expect(model.card?.translation == "EN(maken)", "The word's own translation stays primary")
        #expect(model.card?.insight?.idiomLineText == "Idiom: te maken hebben met — to have to do with",
                "The idiom's meaning shows without an extra tap")
        #expect(model.linkedTokens.isEmpty)
    }

    @Test func draggedPhraseShowsTranslationAndIdiomAfterTheDrag() async throws {
        let model = try makeModel("Dat heeft niets te maken met het weer.", idiom: true)
        let page = try #require(model.page)
        let k = { (word: String) in page.wordIndices.firstIndex { page.tokens[$0].text == word }! }
        let start = CGPoint(x: CGFloat(k("te")) * 60 + 25, y: 10)
        let end = CGPoint(x: CGFloat(k("met")) * 60 + 25, y: 10)
        model.dragChanged(start: start, location: end)
        #expect(model.card?.phase == .selecting)
        #expect(model.card?.insight == nil, "No idiom line while dragging")

        model.dragEnded()
        #expect(model.card?.source == "te maken met")
        #expect(model.card?.insight?.idiomLineText == "Idiom: te maken hebben met — to have to do with")
        await model.translationTask?.value
        #expect(model.card?.translation == "EN(te maken met)")

        model.toggleIdiomReading()
        #expect(model.card?.source == "te maken hebben met")
        #expect(model.card?.translation == "to have to do with")
        model.toggleIdiomReading()
        #expect(model.card?.source == "te maken met")
    }

    @Test func idiomReadingShowsTheGlossAndSavesThePhrase() async throws {
        let translator = FakeTranslator()
        let model = try makeModel("Dat heeft niets te maken met het weer.", idiom: true, translator: translator)
        try tap("heeft", in: model)
        #expect(model.card?.insight?.idiomLineText == "Idiom: te maken hebben met — to have to do with")
        await model.translationTask?.value
        let requests = translator.requests.count

        model.toggleIdiomReading()
        #expect(model.card?.source == "te maken hebben met")
        #expect(model.card?.translation == "to have to do with")
        #expect(model.card?.usesIdiom == true)
        #expect(model.linkedTokens.count == 4)
        #expect(translator.requests.count == requests, "The dictionary meaning needs no translation call")

        let card = try #require(model.card)
        model.toggleSave(card, in: context)
        let saved = try context.fetch(FetchDescriptor<SavedWord>())
        #expect(saved.map(\.term) == ["te maken hebben met"])
        #expect(saved.first?.translation == "to have to do with")

        model.toggleIdiomReading()
        #expect(model.card?.source == "heeft")
        #expect(model.linkedTokens.isEmpty)
    }
}
