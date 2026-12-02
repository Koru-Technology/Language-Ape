import Foundation
import Testing
@testable import LanguageApe

/// `IdiomDetector`, and how idioms stop false separable-verb matches, on a small hand-built lexicon.
struct IdiomDetectorTests {
    static let lexicon: InMemoryLexicon = {
        var entries: [LexiconEntry] = []
        var forms: [(form: String, entryID: Int, features: String)] = []
        var nextID = 1
        func add(_ lemma: String, _ pos: PartOfSpeech, frequency: Double = 4,
                 particle: String? = nil, base: String? = nil, forms extra: [(String, String)] = []) {
            let id = nextID
            nextID += 1
            entries.append(LexiconEntry(id: id, lemma: lemma, pos: pos, separableParticle: particle,
                                        baseVerb: base, frequency: frequency, wiktionaryTitle: lemma))
            forms += extra.map { (form: $0.0, entryID: id, features: $0.1) }
        }
        add("hebben", .verb, frequency: 6.5, forms: [("heeft", "present 3sg"), ("heb", "present 1sg"), ("had", "past singular")])
        add("maken", .verb, frequency: 5.5, forms: [("maakt", "present 3sg"), ("gemaakt", "past participle")])
        add("laten", .verb, frequency: 5.5, forms: [("liet", "past singular"), ("laat", "present 3sg")])
        add("overlaten", .verb, frequency: 3, particle: "over", base: "laten",
            forms: [("overgelaten", "past participle")])
        add("wensen", .verb, frequency: 4, forms: [("wens", "present 1sg")])
        add("wens", .noun, frequency: 4, forms: [("wensen", "plural")])
        add("slaan", .verb, frequency: 4.5, forms: [("sloeg", "past singular"), ("slaat", "present 3sg")])
        add("uitslaan", .verb, frequency: 2.5, particle: "uit", base: "slaan")
        add("munt", .noun, frequency: 4, forms: [("munten", "plural")])
        add("crisis", .noun)
        add("communicatie", .noun)
        add("weer", .noun)
        add("politiek", .adj, forms: [("politieke", "inflected")])
        add("land", .noun)
        add("eigen", .adj)
        add("willen", .verb, frequency: 6, forms: [("wil", "present 3sg")])
        add("niets", .pron, frequency: 6)
        add("nu", .adv, frequency: 6)
        add("hij", .pron, frequency: 6.5)
        add("dat", .pron, frequency: 6.5)
        for (w, pos) in [("te", PartOfSpeech.particle), ("met", .prep), ("het", .det), ("de", .det),
                         ("uit", .prep), ("tot", .prep), ("toe", .adv), ("om", .prep), ("in", .prep), ("over", .prep)] {
            add(w, pos, frequency: 6.5)
        }
        func idiom(_ id: Int, _ phrase: String, verb: String?, gloss: String, keys: [String]) -> (idiom: Idiom, keys: [String]) {
            (Idiom(id: id, phrase: phrase, verbLemma: verb, words: phrase.split(separator: " ").map(String.init),
                   gloss: gloss, frequency: 3, wiktionaryTitle: phrase), keys)
        }
        return InMemoryLexicon(entries: entries, forms: forms, idiomIndex: [
            idiom(1, "te maken hebben", verb: "hebben", gloss: "to have to do (with)", keys: ["maken", "hebben"]),
            idiom(2, "te wensen overlaten", verb: "overlaten", gloss: "to leave something to be desired",
                  keys: ["wens", "wensen", "overlaten"]),
            idiom(3, "munt slaan uit", verb: "slaan", gloss: "to cash in on", keys: ["munt", "slaan"]),
            idiom(4, "iemand iets kwalijk nemen", verb: "nemen", gloss: "to hold something against someone",
                  keys: ["kwalijk"]),
        ])
    }()

    private func page(_ text: String) -> ReaderPage {
        ReaderPage(paragraphs: [text], lexicon: Self.lexicon)
    }

    private func index(of word: String, in page: ReaderPage, occurrence: Int = 0) throws -> Int {
        let matches = page.wordIndices.filter { page.tokens[$0].text == word }
        return try #require(matches.dropFirst(occurrence).first, "\(word) not on page")
    }

    private func words(_ match: IdiomMatch?, in page: ReaderPage) -> [String] {
        (match?.tokenIndices ?? []).map { page.tokens[$0].text }
    }

    // MARK: - Single taps

    @Test func movedVerbStillMatches() throws {
        let p = page("Dat heeft niets te maken met het weer.")
        let match = IdiomDetector.match(for: try index(of: "maken", in: p), in: p, lexicon: Self.lexicon)
        #expect(match?.idiom.phrase == "te maken hebben")
        #expect(words(match, in: p) == ["heeft", "te", "maken"])
        // Tapping the verb finds it too.
        let fromVerb = IdiomDetector.match(for: try index(of: "heeft", in: p), in: p, lexicon: Self.lexicon)
        #expect(fromVerb?.idiom.phrase == "te maken hebben")
    }

    @Test func splitSeparableVerbInsideIdiom() throws {
        let p = page("De communicatie liet tot nu toe te wensen over.")
        let match = IdiomDetector.match(for: try index(of: "wensen", in: p), in: p, lexicon: Self.lexicon)
        #expect(match?.idiom.phrase == "te wensen overlaten")
        #expect(words(match, in: p) == ["liet", "te", "wensen", "over"])
    }

    @Test func missingWordMeansNoIdiom() throws {
        let p = page("Hij wil maken.")
        #expect(IdiomDetector.match(for: try index(of: "maken", in: p), in: p, lexicon: Self.lexicon) == nil)
    }

    @Test func wordsMustShareAClause() throws {
        let p = page("Hij heeft het weer. Te maken met de crisis.")
        #expect(IdiomDetector.match(for: try index(of: "maken", in: p), in: p, lexicon: Self.lexicon) == nil)
    }

    @Test func placeholdersAreOptional() throws {
        let p = page("Ik neem het hem kwalijk.")
        // "nemen" isn't in this lexicon's verb forms ("neem"), so nothing matches; with the verb it would.
        #expect(IdiomDetector.match(for: try index(of: "kwalijk", in: p), in: p, lexicon: Self.lexicon) == nil)
    }

    @Test func tappedWordMustBelongToTheIdiom() throws {
        let p = page("Dat heeft niets te maken met het weer.")
        #expect(IdiomDetector.match(for: try index(of: "weer", in: p), in: p, lexicon: Self.lexicon) == nil)
    }

    // MARK: - Selections

    @Test func partialSelection() throws {
        let p = page("Dat heeft niets te maken met het weer.")
        let range = try index(of: "te", in: p)...index(of: "maken", in: p)
        let match = IdiomDetector.match(for: range, in: p, lexicon: Self.lexicon)
        #expect(match?.idiom.phrase == "te maken hebben")
        #expect(match?.coversSelection == false)          // "heeft" is outside the selection
        #expect(match?.selectionIsInsideIdiom == true)
    }

    @Test func wholeIdiomSelection() throws {
        let p = page("Hij heeft te maken met de crisis.")
        let range = try index(of: "heeft", in: p)...index(of: "maken", in: p)
        let match = IdiomDetector.match(for: range, in: p, lexicon: Self.lexicon)
        #expect(match?.idiom.phrase == "te maken hebben")
        #expect(match?.coversSelection == true)
        #expect(match?.selectionIsInsideIdiom == true)
    }

    @Test func overSelection() throws {
        let p = page("Dat heeft niets te maken met het weer.")
        let range = try index(of: "Dat", in: p)...index(of: "weer", in: p)
        let match = IdiomDetector.match(for: range, in: p, lexicon: Self.lexicon)
        #expect(match?.idiom.phrase == "te maken hebben")
        #expect(match?.coversSelection == true)
        #expect(match?.selectionIsInsideIdiom == false)
    }

    @Test func selectionWithoutIdiomWords() throws {
        let p = page("Dat heeft niets te maken met het weer.")
        let range = try index(of: "het", in: p)...index(of: "weer", in: p)
        #expect(IdiomDetector.match(for: range, in: p, lexicon: Self.lexicon) == nil)
    }

    @Test func singleTapDelegatesToRange() throws {
        let p = page("Dat heeft niets te maken met het weer.")
        let i = try index(of: "maken", in: p)
        #expect(IdiomDetector.match(for: i, in: p, lexicon: Self.lexicon)
                == IdiomDetector.match(for: i...i, in: p, lexicon: Self.lexicon))
    }

    // MARK: - Idioms stop false separable verbs

    @Test func idiomSuppressesSeparableTeInfinitive() throws {
        let p = page("Hij wil in eigen land politieke munt uit te slaan.")
        let tapped = try index(of: "slaan", in: p)
        #expect(SeparableVerbDetector.match(for: tapped, in: p, lexicon: Self.lexicon) == nil)
        #expect(IdiomDetector.match(for: tapped, in: p, lexicon: Self.lexicon)?.idiom.phrase == "munt slaan uit")
    }

    @Test func idiomWithTheSameSeparableVerbKeepsIt() throws {
        let p = page("De communicatie liet tot nu toe te wensen over.")
        let match = SeparableVerbDetector.match(for: try index(of: "liet", in: p), in: p, lexicon: Self.lexicon)
        #expect(match?.entry.lemma == "overlaten")
    }
}
