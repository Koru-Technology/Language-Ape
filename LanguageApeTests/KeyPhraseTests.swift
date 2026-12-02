import Foundation
import Testing
@testable import LanguageApe

/// Dictionary meaning on single words, and separable verbs listed under multi-word and sentence
/// translations.
struct KeyPhraseTests {
    nonisolated static let sentence =
        "Ze scheen het op een of andere manier klaar te spelen overal tegelijk te zijn."

    private func index(of word: String, in page: ReaderPage, occurrence: Int = 0) throws -> Int {
        let matches = page.tokens.indices.filter { page.tokens[$0].isWord && page.tokens[$0].text == word }
        return try #require(matches.dropFirst(occurrence).first)
    }

    // MARK: - Meaning line

    @Test func shortMeaningKeepsTwoSenses() {
        #expect(WordInsight.shortMeaning("to shine; to appear, to seem; to glow") == "to shine; to appear, to seem")
        #expect(WordInsight.shortMeaning("house") == "house")
    }

    @Test func shortMeaningTruncatesLongGlosses() {
        let long = String(repeating: "a physical market place ", count: 8)
        let short = WordInsight.shortMeaning(long)
        #expect(short.count <= 90)
        #expect(short.hasSuffix("…"))
    }

    @Test func meaningFollowsTheReading() {
        let schijnen = LexiconEntry(id: 1, lemma: "schijnen", pos: .verb, gloss: "to shine; to appear, to seem",
                                    wiktionaryTitle: "schijnen")
        var insight = WordInsight(word: "scheen", entry: schijnen)
        #expect(insight.meaningText == "to shine; to appear, to seem")
        insight.reading = .idiom
        #expect(insight.meaningText == nil, "The idiom reading shows the idiom's own meaning instead")
    }

    @Test func noMeaningWithoutAGloss() {
        let entry = LexiconEntry(id: 1, lemma: "x", pos: .noun, wiktionaryTitle: "x")
        #expect(WordInsight(word: "x", entry: entry).meaningText == nil)
    }

    // MARK: - Key phrases

    @Test func displayText() {
        let phrase = KeyPhrase(text: "klaar te spelen", headword: "klaarspelen", meaning: "to manage", tokenIndices: [])
        #expect(phrase.displayText == "klaar te spelen → klaarspelen: to manage")
        let joined = KeyPhrase(text: "opbellen", headword: "opbellen", meaning: "to call", tokenIndices: [])
        #expect(joined.displayText == "opbellen: to call")
    }

    @Test func phraseTextJoinsCloseParts() throws {
        let page = ReaderPage(paragraphs: [Self.sentence])
        let klaar = try index(of: "klaar", in: page), spelen = try index(of: "spelen", in: page)
        #expect(WordInsightBuilder.phraseText(tokens: [spelen, klaar], in: page) == "klaar te spelen")
        let split = ReaderPage(paragraphs: ["Ik bel haar morgen op."])
        let bel = try index(of: "bel", in: split), op = try index(of: "op", in: split)
        #expect(WordInsightBuilder.phraseText(tokens: [bel, op], in: split) == "bel … op")
    }

    @Test func multiWordSelectionListsSeparableVerbs() throws {
        let page = ReaderPage(paragraphs: ["Ik bel haar morgen op."])
        let bel = try index(of: "bel", in: page), op = try index(of: "op", in: page)
        let opbellen = LexiconEntry(id: 1, lemma: "opbellen", pos: .verb, separableParticle: "op", baseVerb: "bellen",
                                    gloss: "to call (on the phone)", wiktionaryTitle: "opbellen")
        let builder = WordInsightBuilder(
            lexicon: InMemoryLexicon(),
            detectSeparable: { index, _, _ in
                index == bel || index == op
                    ? SeparableVerbMatch(entry: opbellen, verbTokenIndex: bel, particleTokenIndex: op) : nil
            },
            splitCompound: { _, _ in nil },
            detectIdiom: { _, _, _ in nil })
        let insight = try #require(builder.insight(for: page.wordIndices.first!...page.wordIndices.last!, in: page))
        #expect(insight.keyPhrases.map(\.displayText) == ["bel … op → opbellen: to call (on the phone)"])
    }

    @Test func suggestionsAreNotListed() throws {
        let page = ReaderPage(paragraphs: ["Je ziet er goed uit."])
        let ziet = try index(of: "ziet", in: page), uit = try index(of: "uit", in: page)
        let uitzien = LexiconEntry(id: 1, lemma: "uitzien", pos: .verb, separableParticle: "uit", baseVerb: "zien",
                                   gloss: "to look", wiktionaryTitle: "uitzien")
        let builder = WordInsightBuilder(
            lexicon: InMemoryLexicon(),
            detectSeparable: { index, _, _ in
                index == ziet ? SeparableVerbMatch(entry: uitzien, verbTokenIndex: ziet, particleTokenIndex: uit,
                                                   confidence: .suggestion) : nil
            },
            splitCompound: { _, _ in nil },
            detectIdiom: { _, _, _ in nil })
        #expect(builder.keyPhrases(in: page.wordIndices.first!...page.wordIndices.last!, page: page).isEmpty)
    }

    @Test func idiomWordsAreNotListedAgain() throws {
        let page = ReaderPage(paragraphs: ["Ik bel haar morgen op."])
        let bel = try index(of: "bel", in: page), op = try index(of: "op", in: page)
        let opbellen = LexiconEntry(id: 1, lemma: "opbellen", pos: .verb, separableParticle: "op",
                                    wiktionaryTitle: "opbellen")
        let idiom = IdiomMatch(idiom: Idiom(id: 1, phrase: "x", words: ["x"], gloss: "x", wiktionaryTitle: "x"),
                               tokenIndices: [bel, op])
        let builder = WordInsightBuilder(
            lexicon: InMemoryLexicon(),
            detectSeparable: { index, _, _ in
                index == bel ? SeparableVerbMatch(entry: opbellen, verbTokenIndex: bel, particleTokenIndex: op) : nil
            },
            splitCompound: { _, _ in nil },
            detectIdiom: { _, _, _ in nil })
        #expect(builder.keyPhrases(in: bel...op, page: page, excluding: idiom).isEmpty)
    }

    // MARK: - Real lexicon

    @Test func userSentenceListsKlaarspelen() throws {
        let page = ReaderPage(paragraphs: [Self.sentence])
        let builder = WordInsightBuilder()
        let all = page.wordIndices.first!...page.wordIndices.last!
        let phrases = builder.keyPhrases(in: all, page: page)
        let klaar = try #require(phrases.first { $0.headword == "klaarspelen" }, "Got \(phrases.map(\.displayText))")
        #expect(klaar.text == "klaar te spelen")
        #expect(klaar.meaning?.contains("manage") == true)

        // The same list appears under the sentence translation when any word of it is tapped.
        let scheen = try index(of: "scheen", in: page)
        #expect(builder.sentenceKeyPhrases(around: scheen, in: page).map(\.headword).contains("klaarspelen"))
    }

    @Test func singleWordGetsDictionaryMeaning() throws {
        let page = ReaderPage(paragraphs: [Self.sentence])
        let insight = try #require(WordInsightBuilder().insight(for: try index(of: "scheen", in: page)...(try index(of: "scheen", in: page)), in: page))
        #expect(insight.meaningText?.contains("seem") == true, "Got \(insight.meaningText ?? "nil")")
    }
}
