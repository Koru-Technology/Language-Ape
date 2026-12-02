import Foundation
import Testing
@testable import LanguageApe

/// `SeparableVerbDetector` on a small hand-built lexicon.
struct SeparableVerbDetectorTests {
    static let lexicon: InMemoryLexicon = {
        var entries: [LexiconEntry] = []
        var forms: [(form: String, entryID: Int, features: String)] = []
        var nextID = 1
        func add(_ lemma: String, _ pos: PartOfSpeech, frequency: Double = 3,
                 particle: String? = nil, base: String? = nil,
                 forms extra: [(String, String)] = []) {
            let id = nextID
            nextID += 1
            entries.append(LexiconEntry(id: id, lemma: lemma, pos: pos, separableParticle: particle,
                                        baseVerb: base, frequency: frequency, wiktionaryTitle: lemma))
            forms += extra.map { (form: $0.0, entryID: id, features: $0.1) }
        }
        // Verbs and their separable compounds.
        add("bellen", .verb, frequency: 4, forms: [
            ("bel", "present 1sg"), ("belt", "present 3sg"), ("belde", "past singular"),
            ("belden", "past plural"), ("gebeld", "past participle"), ("bel", "imperative")])
        add("opbellen", .verb, particle: "op", base: "bellen", forms: [
            ("opbel", "present 1sg"), ("opbelt", "present 3sg"), ("opbelde", "past singular"),
            ("opgebeld", "past participle")])
        add("lopen", .verb, frequency: 4.5, forms: [
            ("loop", "present 1sg"), ("loopt", "present 3sg"), ("liep", "past singular"),
            ("gelopen", "past participle")])
        add("oplopen", .verb, frequency: 2.5, particle: "op", base: "lopen",
            forms: [("oploopt", "present 3sg"), ("opgelopen", "past participle")])
        add("komen", .verb, frequency: 5, forms: [
            ("kom", "present 1sg"), ("komt", "present 3sg"), ("kwam", "past singular"),
            ("gekomen", "past participle")])
        add("terugkomen", .verb, particle: "terug", base: "komen")
        add("aankomen", .verb, particle: "aan", base: "komen")
        add("hebben", .verb, frequency: 6, forms: [("heb", "present 1sg"), ("heeft", "present 3sg")])
        add("proberen", .verb, frequency: 4, forms: [("probeer", "present 1sg")])
        add("weten", .verb, frequency: 5, forms: [("weet", "present 1sg")])
        add("zetten", .verb, frequency: 4, forms: [("zet", "present 1sg")])
        add("inzetten", .verb, particle: "in", base: "zetten", forms: [("inzet", "present 3sg")])
        add("inzet", .noun, frequency: 3.5)
        add("prijzen", .verb, frequency: 3, forms: [("prijst", "present 3sg")])
        add("voorkomen", .verb, particle: "voor", base: "komen")
        add("moeten", .verb, frequency: 6, forms: [("moet", "present 3sg")])
        add("worden", .verb, frequency: 6, forms: [("wordt", "present 3sg")])
        add("zullen", .verb, frequency: 6, forms: [("zouden", "past plural")])
        add("brengen", .verb, frequency: 4.5, forms: [("brengt", "present 3sg")])
        add("meebrengen", .verb, particle: "mee", base: "brengen")
        add("mee", .adv, frequency: 5)
        add("om", .prep, frequency: 6)
        add("toen", .adv, frequency: 5.5)
        add("klant", .noun, frequency: 4.5, forms: [("klanten", "plural")])
        add("zus", .noun, frequency: 4)
        add("van", .prep, frequency: 7)
        add("zich", .pron, frequency: 6)
        // Other words.
        add("bel", .noun, frequency: 3)
        add("straat", .noun, frequency: 4.5)
        add("tijd", .noun, frequency: 5)
        add("op", .prep, frequency: 6)
        add("terug", .adv, frequency: 5)
        add("aan", .prep, frequency: 5.5)
        add("morgen", .adv, frequency: 5)
        for pronoun in ["ik", "je", "me", "hij", "zij", "ze", "haar", "het"] { add(pronoun, .pron, frequency: 6) }
        add("de", .det, frequency: 7)
        add("en", .conj, frequency: 7)
        add("dat", .conj, frequency: 6.5)
        add("wanneer", .adv, frequency: 5)
        add("te", .particle, frequency: 6.5)
        return InMemoryLexicon(entries: entries, forms: forms, inseparable: ["aankomen"])
    }()

    private func match(_ text: String, tapping word: String, occurrence: Int = 0) throws -> SeparableVerbMatch? {
        let page = ReaderPage(paragraphs: [text])
        let indices = page.tokens.indices.filter { page.tokens[$0].isWord && page.tokens[$0].text == word }
        let index = try #require(indices.dropFirst(occurrence).first, "\(word) not in \(text)")
        return SeparableVerbDetector.match(for: index, in: page, lexicon: Self.lexicon)
    }

    private func words(_ match: SeparableVerbMatch?, in text: String) -> (verb: String?, particle: String?) {
        let page = ReaderPage(paragraphs: [text])
        return (match.map { page.tokens[$0.verbTokenIndex].text },
                match?.particleTokenIndex.map { page.tokens[$0].text })
    }

    // MARK: - Split forms

    @Test func mainClauseSplitTappingTheVerb() throws {
        let text = "Ik bel haar morgen op."
        let result = try match(text, tapping: "bel")
        #expect(result?.entry.lemma == "opbellen")
        #expect(words(result, in: text) == ("bel", "op"))
    }

    @Test func mainClauseSplitTappingTheParticle() throws {
        let text = "Ik bel haar morgen op."
        let result = try match(text, tapping: "op")
        #expect(result?.entry.lemma == "opbellen")
        #expect(words(result, in: text) == ("bel", "op"))
    }

    @Test func question() throws {
        let text = "Bel je me op?"
        #expect(try match(text, tapping: "Bel")?.entry.lemma == "opbellen")
        #expect(try match(text, tapping: "op")?.entry.lemma == "opbellen")
    }

    @Test func questionWordStillMainClause() throws {
        #expect(try match("Wanneer bel je me op?", tapping: "bel")?.entry.lemma == "opbellen")
    }

    @Test func imperative() throws {
        let text = "Bel me morgen op!"
        let result = try match(text, tapping: "Bel")
        #expect(result?.entry.lemma == "opbellen")
        #expect(words(result, in: text) == ("Bel", "op"))
    }

    @Test func pastTenseSplit() throws {
        #expect(try match("Hij belde haar gisteren op.", tapping: "belde")?.entry.lemma == "opbellen")
    }

    @Test func multipleClauses() throws {
        let text = "Hij belt haar op en zij komt morgen terug."
        let first = try match(text, tapping: "belt")
        #expect(first?.entry.lemma == "opbellen")
        #expect(words(first, in: text) == ("belt", "op"))
        let second = try match(text, tapping: "komt")
        #expect(second?.entry.lemma == "terugkomen")
        #expect(words(second, in: text) == ("komt", "terug"))
        #expect(try match(text, tapping: "terug")?.entry.lemma == "terugkomen")
    }

    @Test func particleNeverCrossesAClauseBoundary() throws {
        // "op" belongs to the second clause, which has no form of bellen.
        #expect(try match("Ik bel haar, ze komt op tijd.", tapping: "bel") == nil)
    }

    // MARK: - Prepositions and inseparable verbs

    @Test func prepositionIsNotAParticle() throws {
        #expect(try match("Hij loopt op straat.", tapping: "loopt") == nil)
        #expect(try match("Hij loopt op straat.", tapping: "op") == nil)
    }

    @Test func inseparableVerbIsNeverMatched() throws {
        #expect(try match("Hij komt morgen aan.", tapping: "komt") == nil)
    }

    @Test func plainVerbWithoutParticle() throws {
        #expect(try match("Ik bel haar morgen.", tapping: "bel") == nil)
    }

    @Test func nounHomographIsNotAVerb() throws {
        // "de bel" is a noun; there's no finite verb to pair with "op".
        #expect(try match("De bel gaat op.", tapping: "op") == nil)
    }

    // MARK: - Joined forms

    @Test func subordinateClauseJoinedForm() throws {
        let text = "Ik weet dat ik haar opbel."
        let result = try match(text, tapping: "opbel")
        #expect(result?.entry.lemma == "opbellen")
        #expect(result?.particleTokenIndex == nil)
        #expect(words(result, in: text).verb == "opbel")
    }

    @Test func pastParticiple() throws {
        let result = try match("Ik heb haar opgebeld.", tapping: "opgebeld")
        #expect(result?.entry.lemma == "opbellen")
        #expect(result?.particleTokenIndex == nil)
    }

    @Test func nounHomographOfAJoinedFormNeedsVerbEvidence() throws {
        #expect(try match("Zij prijst de inzet van haar zus.", tapping: "inzet") == nil)
        #expect(try match("Ik weet dat hij zich inzet.", tapping: "inzet")?.entry.lemma == "inzetten")
    }

    @Test func joinedInfinitiveAfterTeIsInseparable() throws {
        // "om het te voorkomen" is voorkómen (to prevent); separable voorkomen reads "voor te komen".
        #expect(try match("Ik bel haar om het te voorkomen.", tapping: "voorkomen") == nil)
    }

    @Test func passiveParticipleIsInseparable() throws {
        #expect(try match("Dat moet voorkomen worden.", tapping: "voorkomen") == nil)
    }

    @Test func particleBeforeAClauseFinalVerbCluster() throws {
        let text = "Ik weet dat zij haar mee zouden brengen."
        for word in ["mee", "brengen"] {
            let result = try match(text, tapping: word)
            #expect(result?.entry.lemma == "meebrengen", "tapping \(word)")
            #expect(words(result, in: text) == ("brengen", "mee"), "tapping \(word)")
        }
    }

    @Test func abbreviationDoesNotEndTheClause() throws {
        let text = "Toen belde O.J. haar op."
        let result = try match(text, tapping: "belde")
        #expect(result?.entry.lemma == "opbellen")
        #expect(words(result, in: text) == ("belde", "op"))
    }

    @Test func extraposedClauseAfterParticle() throws {
        #expect(try match("Hij belt haar op om te weten of ze komt.", tapping: "belt")?.entry.lemma == "opbellen")
    }

    @Test func attributiveTeInfinitiveIsNotSeparable() throws {
        #expect(try match("Ik zie de op te bellen klanten.", tapping: "bellen") == nil)
    }

    @Test func particleBeforeAColonIsAStrandedPreposition() throws {
        #expect(try match("Hij komt aan:", tapping: "komt") == nil)
        #expect(try match("Je bel op:", tapping: "bel") == nil)
    }

    @Test func teInfinitive() throws {
        let text = "Ik probeer haar op te bellen."
        for word in ["op", "te", "bellen"] {
            let result = try match(text, tapping: word)
            #expect(result?.entry.lemma == "opbellen", "tapping \(word)")
            #expect(words(result, in: text) == ("bellen", "op"), "tapping \(word)")
        }
    }

    @Test func nonWordTokenHasNoMatch() throws {
        let page = ReaderPage(paragraphs: ["Ik bel haar op."])
        let space = try #require(page.tokens.indices.first { !page.tokens[$0].isWord })
        #expect(SeparableVerbDetector.match(for: space, in: page, lexicon: Self.lexicon) == nil)
        #expect(SeparableVerbDetector.match(for: 999, in: page, lexicon: Self.lexicon) == nil)
    }
}
