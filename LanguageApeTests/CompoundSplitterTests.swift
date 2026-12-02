import Foundation
import Testing
@testable import LanguageApe

/// `CompoundSplitter` on a small hand-built lexicon.
struct CompoundSplitterTests {
    static let lexicon: InMemoryLexicon = {
        var entries: [LexiconEntry] = []
        var forms: [(form: String, entryID: Int, features: String)] = []
        func add(_ lemma: String, _ frequency: Double, pos: PartOfSpeech = .noun,
                 articles: [Article] = [], forms extra: [(String, String)] = []) {
            let id = entries.count + 1
            entries.append(LexiconEntry(id: id, lemma: lemma, pos: pos, articles: articles,
                                        frequency: frequency, wiktionaryTitle: lemma))
            forms += extra.map { (form: $0.0, entryID: id, features: $0.1) }
        }
        add("gemeente", 4.5, articles: [.de])
        add("belasting", 4.2, articles: [.de])
        add("aanslag", 3.8, articles: [.de])
        add("boek", 5, articles: [.het], forms: [("boeken", "plural")])
        add("kast", 4, articles: [.de])
        add("aanwezigheid", 3.5, articles: [.de])
        add("lijst", 4.5, articles: [.de])
        add("verkeer", 4.5, articles: [.het])
        add("ver", 5, pos: .adj)
        add("keer", 5, articles: [.de])
        add("kind", 5.5, articles: [.het], forms: [("kinderen", "plural")])
        add("kin", 3, articles: [.de])
        add("deur", 4.8, articles: [.de])
        add("huis", 5.5, articles: [.het])
        add("bel", 3.2, articles: [.de])
        add("e", 1, pos: .other)
        add("mail", 4, articles: [.de])
        add("adres", 4.3, articles: [.het])
        add("zeldzaam", 0.5, pos: .adj)
        add("woord", 5, articles: [.het])
        add("lucht", 5, articles: [.de])
        add("vaart", 3.5, articles: [.de])
        add("luchtvaart", 3.8, articles: [.de])
        add("autoriteit", 3.6, articles: [.de], forms: [("autoriteiten", "plural")])
        add("uniform", 3.5, articles: [.het])
        add("uniforme", 3.0, pos: .adj)
        add("ring", 4, articles: [.de])
        add("tet", 0.8)
        add("anus", 2.5, articles: [.de])
        add("trouw", 4, articles: [.de])
        return InMemoryLexicon(entries: entries, forms: forms)
    }()

    private func split(_ word: String) -> CompoundSplit? {
        CompoundSplitter.split(word, lexicon: Self.lexicon)
    }

    @Test func threePartCompound() throws {
        let result = try #require(split("gemeentebelastingaanslag"))
        #expect(result.parts == ["gemeente", "belasting", "aanslag"])
        #expect(result.linkers == ["", ""])
        #expect(result.head?.lemma == "aanslag")
        #expect(result.head?.articles == [.de])
    }

    @Test func linkingEn() throws {
        let result = try #require(split("boekenkast"))
        #expect(result.parts == ["boek", "kast"])
        #expect(result.linkers == ["en"])
        #expect(result.partEntries.map { $0?.lemma } == ["boek", "kast"])
    }

    @Test func linkingS() throws {
        let result = try #require(split("aanwezigheidslijst"))
        #expect(result.parts == ["aanwezigheid", "lijst"])
        #expect(result.linkers == ["s"])
    }

    @Test func knownSubCompoundsStayWhole() throws {
        let result = try #require(split("luchtvaartautoriteiten"))
        #expect(result.parts == ["luchtvaart", "autoriteiten"])
        #expect(result.head?.lemma == "autoriteit")
    }

    @Test func derivationalSuffixIsNotAHead() {
        #expect(split("uniformering") == nil)     // not uniforme + ring
    }

    @Test func realRingCompoundStillSplits() throws {
        #expect(split("trouwring")?.parts == ["trouw", "ring"])
    }

    @Test func rareShortPartsAreNotUsed() {
        #expect(split("tetanus") == nil)          // not tet + anus
    }

    @Test func headGivesTheArticle() throws {
        // "deur" is de, "huis" is het: the compound takes the head's article.
        #expect(split("huisdeur")?.head?.articles == [.de])
        #expect(split("deurhuis")?.head?.articles == [.het])
    }

    @Test func keepsTheWordsCasing() throws {
        let result = try #require(split("Boekenkast"))
        #expect(result.parts == ["Boek", "kast"])
    }

    @Test func knownWordsAreNeverSplit() {
        #expect(split("verkeer") == nil)       // not ver + keer
        #expect(split("kinderen") == nil)      // a known plural, not kin + deren
    }

    @Test func knownWordsCanBeSplitOnRequest() {
        #expect(CompoundSplitter.split("verkeer", lexicon: Self.lexicon, splitKnownWords: true)?.parts == ["ver", "keer"])
    }

    @Test func unknownHeadIsNotSplit() {
        #expect(split("gemeentefoobar") == nil)
        #expect(split("boekxyz") == nil)
    }

    @Test func rarePartsDoNotJustifyASplit() {
        #expect(split("zeldzaamzeldzaam") == nil)
    }

    @Test func shortAndNonWordInputs() {
        #expect(split("") == nil)
        #expect(split("huis") == nil)
        #expect(split("huis123deur") == nil)
    }

    @Test func hyphenatedCompound() throws {
        let result = try #require(split("e-mailadres"))
        #expect(result.parts == ["e", "mail", "adres"])
        #expect(result.linkers == ["", ""])
        #expect(result.head?.lemma == "adres")
    }

    @Test func hyphenatedWithUnknownPartIsNotSplit() {
        #expect(split("foo-huis") == nil)
    }

    @Test func trailingPunctuationIsIgnored() throws {
        #expect(split("boekenkast.")?.parts == ["boek", "kast"])
    }
}
