import Foundation

/// A separable verb found around a tapped word: "Ik **bel** haar morgen **op**" → opbellen.
nonisolated struct SeparableVerbMatch: Sendable, Hashable {
    /// The separable verb's entry ("opbellen").
    var entry: LexiconEntry
    /// Token index of the finite verb part ("bel").
    var verbTokenIndex: Int
    /// Token index of the particle ("op"), or nil for a joined form ("opgebeld", "op te bellen"
    /// reports the particle's index too).
    var particleTokenIndex: Int?
    /// `.high`: the reader applies the separable verb automatically (with a toggle back).
    /// `.suggestion`: the reader only offers it.
    var confidence: Confidence = .high

    enum Confidence: Sendable, Hashable { case high, suggestion }
}

/// Finds separable verbs split across a clause (and joined forms) on a `ReaderPage`.
///
/// Rules, in order (precision over recall: the reader applies `.high` matches automatically):
/// 1. **Joined form**: the tapped word is itself a form of a separable verb ("opgebeld", "opbelt").
///    A finite joined form only counts in a subordinate (verb-final) clause, since main clauses split
///    separable verbs, so "Het komt voor" never reads as one word and "Dat voorkomt problemen" is the
///    inseparable "voorkómen". A verb with an inseparable twin of the same spelling (voorkomen,
///    ondergaan, onderhouden) only counts in the separable participle with "ge" inside
///    ("voorgekomen"). A form that is also a noun or adjective ("het voorstel", "de aanval") needs
///    a subject pronoun or a verb before it.
/// 2. **te-infinitive**: particle + "te" + infinitive ("op te bellen"). Not after "om" ("niemand om
///    mee te spelen"), not with "om" as the particle, and not when an R-word (er, daar, hier, waar)
///    or circumposition opener in the clause claims the particle ("er iets aan te doen", "met alle
///    winden mee te waaien").
/// 3. **Split form**: in a main clause, the clause's finite verb (its first word whose preferred
///    reading is a verb, or that a subject pronoun stands next to) and, to its right in the same
///    clause, a particle that forms a known separable verb with it. The rightmost valid particle wins.
///    The particle may end the clause or be followed only by non-finite verbs (`.high`), or by a
///    preposition or clause opener (`.suggestion`). Rejected when the particle:
///    - follows a determiner or preposition ("op weg", "in stand", "over de weg") — it's a noun;
///    - closes a circumposition opened earlier in the clause ("tot nu toe", "naar … toe", "van … af");
///    - is a stranded preposition of an R-word ("daar heeft hij voor gezorgd": an R-word with
///      non-finite verbs after the particle). An R-word with a clause-final particle ("Je ziet er
///      goed uit") is only a `.suggestion`;
///    - is followed by a quoted word, or coordinated with another particle ("stemden voor en tegen").
///    Copula and modal base verbs (zijn, worden, kunnen, …) never form separable verbs here;
///    "hebben" (aanhebben, voorhebben) only as a suggestion.
/// 4. **Verb cluster**: a particle directly followed by the clause-final verbs, one of which it
///    combines with ("die passagiers mee zouden brengen"), with the same R-word and noun guards.
/// Rare separable verbs (low frequency) are only suggested. Verbs listed as inseparable
/// (`Lexicon.isInseparable`) are never matched, and a match whose words belong to a Dutch idiom
/// with a different verb (`IdiomDetector`: "munt uit te slaan" is "munt slaan uit", not
/// "uitslaan") is dropped.
nonisolated enum SeparableVerbDetector {
    /// Separable verbs below this Zipf frequency are only suggested, never applied automatically.
    static let rareVerbZipf = 2.0

    /// The separable verb that the word token at `tokenIndex` belongs to, if any. Works whether the
    /// tapped token is the verb part or the particle.
    static func match(for tokenIndex: Int, in page: ReaderPage, lexicon: any Lexicon) -> SeparableVerbMatch? {
        guard page.tokens.indices.contains(tokenIndex), page.tokens[tokenIndex].isWord else { return nil }
        let context = Context(page: page, lexicon: lexicon)
        guard var match = context.rawMatch(for: tokenIndex) else { return nil }
        if context.belongsToOtherIdiom(match) { return nil }
        if match.entry.frequency < rareVerbZipf { match.confidence = .suggestion }
        return match
    }

    /// The word-token indices of the clause containing `tokenIndex` (shared with `IdiomDetector`).
    static func clause(containing tokenIndex: Int, in page: ReaderPage, lexicon: any Lexicon) -> [Int]? {
        guard page.tokens.indices.contains(tokenIndex), page.tokens[tokenIndex].isWord else { return nil }
        return Context(page: page, lexicon: lexicon).clause(containing: tokenIndex)
    }

    // MARK: - Word lists

    /// Words that open a subordinate clause (verb-final, so separable verbs stay joined).
    static let subordinators: Set<String> = [
        "dat", "omdat", "als", "wanneer", "toen", "terwijl", "voordat", "nadat", "zodat", "zodra",
        "hoewel", "indien", "tenzij", "totdat", "sinds", "doordat", "ofschoon", "mits", "zoals",
        "die", "wat", "wie", "welke", "waar", "waarom", "waardoor", "waarmee", "waarin", "waarop",
        "waarover", "waaruit", "waarvan", "waarnaar", "waaraan", "waarbij", "hoe", "of",
    ]

    /// Unambiguous determiners ("het" is left out: it's also the pronoun in "Het regent").
    static let determiners: Set<String> = [
        "de", "een", "deze", "dit", "elke", "ieder", "iedere", "geen", "mijn", "jouw", "uw",
        "onze", "ons", "hun", "zo'n", "welk", "welke", "wiens", "wier",
    ]

    /// Subject and object pronouns: evidence that a following word is a verb ("dat ik haar opbel").
    static let pronouns: Set<String> = [
        "ik", "je", "jij", "u", "hij", "zij", "ze", "het", "we", "wij", "jullie", "men", "er",
        "me", "mij", "jou", "hem", "haar", "ons", "hen", "hun", "zich", "mezelf", "zichzelf",
    ]

    /// Forms of "worden", the passive auxiliary.
    static let passiveAuxiliaries: Set<String> = ["word", "wordt", "worden", "werd", "werden"]

    /// Words that start an extraposed clause or infinitive after a clause-final particle.
    static let clauseOpeners: Set<String> = [
        "dat", "om", "of", "omdat", "als", "wanneer", "zodat", "hoe", "waar", "wat", "wie", "welke",
        "terwijl", "toen", "voordat", "nadat", "zodra", "hoewel", "tenzij",
    ]

    /// Subject pronouns: a verb next to one is finite ("Ik bel", "Bel je"). "het" is left out: it's
    /// also the article ("het voorstel").
    static let subjectPronouns: Set<String> = [
        "ik", "jij", "je", "hij", "zij", "ze", "we", "wij", "jullie", "u", "men",
    ]

    /// Unambiguous object and reflexive pronouns ("haar", "ons" and "hun" are also possessives).
    static let objectPronouns: Set<String> = ["zich", "me", "mij", "jou", "hem", "hen", "mezelf", "zichzelf"]

    /// Words that combine with a stranded preposition ("daar … voor", "er … aan"): pronominal adverbs.
    static let rWords: Set<String> = [
        "er", "d'r", "daar", "hier", "waar", "ergens", "nergens", "overal", "elders",
    ]

    /// Circumpositions: an opener earlier in the clause claims the closing word, so it isn't a
    /// particle ("tot nu toe", "naar de deur toe", "van het begin af", "met alle winden mee").
    static let circumpositions: [String: Set<String>] = [
        "toe": ["tot", "naar"],
        "af": ["van", "op"],
        "uit": ["van", "boven"],
        "heen": ["door", "om", "langs", "over", "naar"],
        "aan": ["achter", "tegen"],
        "in": ["tegen"],
        "door": ["onder"],
        "mee": ["met"],
        "vandaan": ["uit", "van"],
        "langs": ["aan"],
        "binnen": ["naar"],
        "buiten": ["naar"],
        "op": ["naar"],
    ]

    /// Base verbs that don't form separable verbs a learner would want ("is … voor" isn't "voorzijn").
    static let excludedBaseVerbs: Set<String> = [
        "zijn", "worden", "zullen", "kunnen", "moeten", "mogen", "willen", "wezen",
    ]

    /// Base verbs whose separable compounds are real but usually a misreading ("heb … aan").
    static let doubtfulBaseVerbs: Set<String> = ["hebben"]

    /// Words that work as particles, for spotting "voor en tegen", "voor en na".
    static let particleLike: Set<String> = [
        "voor", "tegen", "na", "af", "aan", "op", "in", "uit", "mee", "door", "over", "om", "toe",
        "weg", "bij", "neer", "terug", "achter", "onder", "boven",
    ]

    /// Clause openers that may follow a clause-final particle ("kondigde aan dat …", "stelt voor
    /// om …"). Free relatives ("voor wie", "voor wat") are left out: there the particle is a preposition.
    static let extrapositionOpeners: Set<String> = ["dat", "om", "of", "omdat", "zodat"]

    /// Common prepositions, whatever reading the lexicon ranks first ("op weg", "ten onder").
    static let prepositions: Set<String> = [
        "op", "in", "aan", "naar", "van", "met", "voor", "bij", "uit", "over", "door", "om", "tot",
        "tegen", "onder", "achter", "ten", "ter", "per", "zonder", "sinds", "tijdens", "na", "rond",
        "langs", "tussen", "binnen", "buiten", "boven", "naast", "vanaf", "vanuit", "via",
    ]

    /// Coordinators start a new clause but keep main-clause word order.
    static let coordinators: Set<String> = ["en", "maar", "want", "dus", "of", "noch"]

    // MARK: - Analysis

    private struct Context {
        let page: ReaderPage
        let lexicon: any Lexicon

        func word(_ index: Int) -> String { page.tokens[index].text.lowercased() }

        /// Separable-verb entries `form` is a (joined) form of.
        func separableEntries(forForm form: String) -> [LexiconEntry] {
            var seen = Set<Int>()
            return lexicon.analyses(of: form)
                .map(\.entry)
                .filter { $0.pos == .verb && $0.isSeparable && !lexicon.isInseparable($0.lemma) }
                .filter { seen.insert($0.id).inserted }
        }

        /// The separable verb `particle` + `baseVerb`, if the lexicon has it.
        func separableEntry(particle: String, baseVerb: String) -> LexiconEntry? {
            guard lexicon.separableParticles(forBaseVerb: baseVerb).contains(particle) else { return nil }
            return lexicon.entries(lemma: particle + baseVerb).first {
                $0.pos == .verb && $0.separableParticle?.lowercased() == particle
                    && $0.baseVerb?.lowercased() == baseVerb && !lexicon.isInseparable($0.lemma)
            }
        }

        // MARK: Raw match

        func rawMatch(for tokenIndex: Int) -> SeparableVerbMatch? {
            // 1. Joined form.
            if let match = joinedMatch(at: tokenIndex) { return match }
            // 2. te-infinitive, tapped on the particle, "te" or the verb.
            if let match = teInfinitive(around: tokenIndex) { return match }

            // 3. Split form, from the finite verb of a main clause.
            guard let clause = clause(containing: tokenIndex) else { return nil }
            if isSubordinate(clause) {
                return clusterMatch(touching: tokenIndex, in: clause)
            }
            if let match = splitMatch(verbAt: tokenIndex, in: clause) { return match }
            // Tapped the particle: find the verb on its left whose best particle is this one.
            for verbIndex in clause where verbIndex < tokenIndex {
                if let match = splitMatch(verbAt: verbIndex, in: clause), match.particleTokenIndex == tokenIndex {
                    return match
                }
            }
            // 4. Particle before a clause-final verb cluster: "... die passagiers mee zouden brengen".
            return clusterMatch(touching: tokenIndex, in: clause)
        }

        func clusterMatch(touching tokenIndex: Int, in clause: [Int]) -> SeparableVerbMatch? {
            for particleIndex in clause where particleIndex <= tokenIndex {
                if let match = clusterMatch(particleAt: particleIndex, in: clause),
                   match.particleTokenIndex == tokenIndex || match.verbTokenIndex == tokenIndex {
                    return match
                }
            }
            return nil
        }

        // MARK: Idioms

        /// Whether the match's words belong to an idiom built on a different verb: "munt uit te slaan"
        /// is "munt slaan uit", "liet tot nu toe te wensen over" is "te wensen overlaten".
        func belongsToOtherIdiom(_ match: SeparableVerbMatch) -> Bool {
            let lemma = match.entry.lemma.lowercased()
            for index in [match.verbTokenIndex, match.particleTokenIndex].compactMap({ $0 }) {
                guard let idiom = IdiomDetector.match(for: index, in: page, lexicon: lexicon) else { continue }
                let idiomVerb = idiom.idiom.verbLemma?.lowercased()
                if idiomVerb == lemma || idiom.idiom.words.contains(lemma) { continue }
                let covered = Set(idiom.tokenIndices)
                if covered.contains(match.verbTokenIndex) || match.particleTokenIndex.map(covered.contains) == true {
                    return true
                }
            }
            return false
        }

        // MARK: Joined forms

        /// The separable verb the word at `index` is a joined form of, guarded against noun and
        /// adjective homographs, inseparable twins and main-clause finite forms.
        func joinedMatch(at index: Int) -> SeparableVerbMatch? {
            let form = word(index)
            let all = lexicon.analyses(of: form)
            let separable = all.filter {
                $0.entry.pos == .verb && $0.entry.isSeparable && !lexicon.isInseparable($0.entry.lemma)
                    && !$0.features.contains("present participle")
            }
            guard let first = separable.first, let particle = first.entry.separableParticle?.lowercased() else { return nil }
            let entry = first.entry
            let previous = previousWord(index).map(word(_:))
            // "te voorkomen" is the inseparable verb; separable verbs put "te" inside ("voor te komen").
            if previous == "te" { return nil }
            // The separable participle puts "ge" after the particle: "opgebeld", "voorgekomen".
            let isGeParticiple = form.hasPrefix(particle + "ge")
                && separable.contains { $0.features.contains("past participle") }
            // "voorkomen", "ondergaan", "onderhouden" also exist as inseparable verbs; only the
            // separable participle tells them apart.
            // A real twin conjugates without "ge" after the particle ("ondergaan", not "ondergegaan");
            // a duplicate entry of the separable verb itself doesn't count.
            let hasInseparableTwin = lexicon.entries(lemma: entry.lemma).contains { twin in
                guard twin.pos == .verb, !twin.isSeparable else { return false }
                if lexicon.isInseparable(twin.lemma) { return true }
                guard let participle = twin.pastParticiple?.lowercased() else { return false }
                return !participle.hasPrefix(particle + "ge")
            }
            if hasInseparableTwin && !isGeParticiple { return nil }
            // A separable participle has "ge" after the particle unless its base verb starts with an
            // unstressed prefix ("aanbetaald"); "overreden", "doorboord" are inseparable participles.
            let participleOnly = separable.allSatisfy { $0.features.contains("past participle") }
            if participleOnly, !isGeParticiple {
                let base = entry.baseVerb?.lowercased() ?? ""
                if !["be", "ge", "ver", "her", "ont", "er"].contains(where: base.hasPrefix) { return nil }
            }
            // Main clauses split separable verbs, so a joined finite form there is another word
            // ("Dat voorkomt problemen") or a misreading.
            let finiteOnly = separable.allSatisfy { analysis in
                let f = analysis.features
                return f.hasPrefix("present ") || f.hasPrefix("past singular") || f.hasPrefix("past plural")
                    || f == "imperative" || f == "subjunctive"
            }
            if finiteOnly, !isVerbFinal(index) { return nil }
            // A form that is also a noun or adjective ("het voorstel", "de aanval", "na afloop") needs
            // a subject pronoun or a verb right before it.
            let hasOtherReading = all.contains { $0.entry.pos != .verb }
            if hasOtherReading {
                guard let previousIndex = previousWord(index) else { return nil }
                let previousWord = word(previousIndex)
                let previousIsVerb = preferredVerbLemma(previousIndex) != nil
                let isInfinitive = separable.contains { $0.features.isEmpty || $0.features.contains("infinitive") }
                guard previousIsVerb || SeparableVerbDetector.subjectPronouns.contains(previousWord)
                        || SeparableVerbDetector.objectPronouns.contains(previousWord)
                        || (isInfinitive && followsAuxiliary(index) && endsVerbCluster(index)) else { return nil }
            }
            // "voorkomen worden" is a passive participle; a separable participle would read "voorgekomen".
            if let next = nextWord(index), SeparableVerbDetector.passiveAuxiliaries.contains(word(next)),
               !separable.contains(where: { $0.features.contains("past participle") }) {
                return nil
            }
            return SeparableVerbMatch(entry: entry, verbTokenIndex: index, particleTokenIndex: nil, confidence: .high)
        }

        // MARK: Clauses

        /// The word-token indices of the clause containing `index`. Clauses end at sentence
        /// punctuation, commas, semicolons, colons and paragraph breaks, and a new clause starts
        /// at a subordinator or coordinator.
        func clause(containing index: Int) -> [Int]? {
            var start = index
            var i = index - 1
            while i >= 0 {
                let token = page.tokens[i]
                if !token.isWord {
                    if breaksClause(i) { break }
                } else {
                    start = i
                    if startsClause(i) { break }
                }
                i -= 1
            }
            var result: [Int] = []
            i = start
            while i < page.tokens.count {
                let token = page.tokens[i]
                if !token.isWord {
                    if breaksClause(i) { break }
                } else {
                    if i > start, startsClause(i) { break }
                    result.append(i)
                }
                i += 1
            }
            return result.contains(index) ? result : nil
        }

        static func isClauseBreak(_ text: String) -> Bool {
            text.contains { ".!?;:,\n…\"“”".contains($0) }
        }

        /// Whether the non-word token at `index` ends a clause. A period after a single letter is
        /// an abbreviation ("O.J. Simpson"), not a sentence end.
        func breaksClause(_ index: Int) -> Bool {
            let text = page.tokens[index].text
            guard Self.isClauseBreak(text) else { return false }
            if text.trimmingCharacters(in: .whitespaces) == ".", index > 0, page.tokens[index - 1].isWord,
               page.tokens[index - 1].text.count == 1 {
                return false
            }
            return true
        }

        /// Whether the word at `index` opens a new clause.
        func startsClause(_ index: Int) -> Bool {
            let w = word(index)
            // A clause opener needs something to open: "Hij neemt zijn taken waar." ends on "waar".
            guard nextWord(index) != nil else { return false }
            if SeparableVerbDetector.coordinators.contains(w) { return true }
            guard SeparableVerbDetector.subordinators.contains(w) else { return false }
            // "die", "dat", "wat", "wie" and "welke" are also pronouns and determiners ("Ik zie dat
            // huis"), so mid-sentence they only open a clause after a comma, which `isClauseBreak`
            // already handles. Sentence-initially they do open one.
            if ["die", "dat", "wat", "wie", "welke"].contains(w) {
                return isFirstWordOfSentence(index)
            }
            return true
        }

        func isFirstWordOfSentence(_ index: Int) -> Bool {
            var i = index - 1
            while i >= 0 {
                let token = page.tokens[i]
                if token.isWord { return false }
                if token.text.contains(where: { ".!?\n".contains($0) }) { return true }
                i -= 1
            }
            return true
        }

        /// A clause opened by a subordinator is verb-final: no split separable verbs there.
        func isSubordinate(_ clause: [Int]) -> Bool {
            guard let first = clause.first else { return false }
            let w = word(first)
            if SeparableVerbDetector.coordinators.contains(w) { return false }
            guard SeparableVerbDetector.subordinators.contains(w) else { return false }
            // A question word or fronted pronoun followed directly by a finite verb keeps main-clause
            // order: "Wanneer bel je me op?", "Wat doe je?", "Dat weet ik niet."
            if clause.count > 1, isFiniteVerb(clause[1]) { return false }
            return true
        }

        // MARK: Word classes

        func analyses(_ index: Int) -> [Analysis] { lexicon.analyses(of: word(index)) }

        func verbAnalyses(_ index: Int) -> [Analysis] {
            analyses(index).filter { $0.entry.pos == .verb && !$0.entry.isSeparable }
        }

        /// A verb form that can be the finite verb of a main clause.
        func isFiniteVerb(_ index: Int) -> Bool {
            verbAnalyses(index).contains { Self.isFinite($0.features) }
        }

        /// The word's ranked lemma candidates, using the word before it as a cue ("de bel" → noun).
        func lemmaCandidates(_ index: Int) -> [String] {
            let previous = previousWord(index).map(word(_:))
            return Lemmatizer.lemmaCandidates(of: page.tokens[index].text,
                                              cue: Lemmatizer.cue(after: previous), lexicon: lexicon)
        }

        /// The verb lemma the word most likely is, when its preferred reading is a verb: "was" →
        /// "zijn" (not "wassen"), "week" → nil (the noun), "branden" after "een reeks" → nil.
        func preferredVerbLemma(_ index: Int) -> String? {
            guard let top = lemmaCandidates(index).first else { return nil }
            let verbs = verbAnalyses(index).map { $0.entry.lemma.lowercased() }
            return verbs.contains(top) ? top : nil
        }

        /// The verb lemma of a finite verb candidate: its preferred reading, or, next to a subject
        /// pronoun ("Ik bel", "Bel je"), its most frequent verb reading.
        func finiteVerbLemma(_ index: Int, allowBareImperative: Bool = false) -> String? {
            let w = word(index)
            // "zeventien stemmen", "71 percent": after a number it's a noun.
            if let previous = previousWord(index) {
                let p = word(previous)
                if p.allSatisfy(\.isNumber) || analyses(previous).first?.entry.pos == .num { return nil }
            }
            if SeparableVerbDetector.pronouns.contains(w) || SeparableVerbDetector.determiners.contains(w) { return nil }
            let finite = verbAnalyses(index).filter { Self.isFinite($0.features) }
            guard !finite.isEmpty else { return nil }
            if let preferred = preferredVerbLemma(index), finite.contains(where: { $0.entry.lemma.lowercased() == preferred }) {
                return preferred
            }
            let neighbours = [previousWord(index), nextWord(index)].compactMap { $0 }.map(word(_:))
            if neighbours.contains(where: SeparableVerbDetector.subjectPronouns.contains) {
                return finite.first?.entry.lemma.lowercased()
            }
            // A verb with a reflexive after it: "vroeg zich af", "schaam je".
            if let next = nextWord(index), ["zich", "me", "mezelf", "zichzelf"].contains(word(next)) {
                return finite.first?.entry.lemma.lowercased()
            }
            if isFirstWordOfSentence(index) {
                // An imperative or inverted verb opens its sentence with a pronoun after it: "Bel me op!".
                if let next = nextWord(index), SeparableVerbDetector.pronouns.contains(word(next)) {
                    return finite.first?.entry.lemma.lowercased()
                }
                // A bare imperative: "Doe de deur dicht!", "Voeg de boter toe", "Hou op!". Only when
                // the clause has no other finite verb (see `finiteVerbPosition`).
                if allowBareImperative, let imperative = finite.first(where: { $0.features.contains("imperative") }) {
                    return imperative.entry.lemma.lowercased()
                }
            }
            return nil
        }

        /// Auxiliaries and modals that take a bare infinitive ("kan zich voorstellen", "mogen meedraaien").
        static let infinitiveAuxiliaries: Set<String> = [
            "kunnen", "willen", "moeten", "zullen", "mogen", "gaan", "laten", "blijven", "komen", "durven",
        ]

        /// The word ends its clause's verb cluster: nothing but punctuation, a coordinator or a clause
        /// opener follows, and it isn't preceded by a determiner, adjective or preposition
        /// ("kan zich voorstellen dat …", not "ten aanzien van", "het inkomen", "een zeldzaam optreden").
        func endsVerbCluster(_ index: Int) -> Bool {
            if let next = nextWord(index) {
                let w = word(next)
                guard SeparableVerbDetector.coordinators.contains(w)
                        || SeparableVerbDetector.extrapositionOpeners.contains(w) else { return false }
            }
            guard let previous = previousWord(index) else { return true }
            let previousWord = word(previous)
            if SeparableVerbDetector.determiners.contains(previousWord) || previousWord == "het" { return false }
            let readings = analyses(previous)
            return !readings.isEmpty && !readings.allSatisfy { [.adj, .prep, .det].contains($0.entry.pos) }
                && !isPreposition(previous)
        }

        /// An auxiliary or modal earlier in the word's clause.
        func followsAuxiliary(_ index: Int) -> Bool {
            guard let clause = clause(containing: index) else { return false }
            return clause.contains { $0 < index && (preferredVerbLemma($0).map(Self.infinitiveAuxiliaries.contains) ?? false) }
        }

        /// Whether the word at `index` stands in a verb-final (subordinate) clause: scanning left
        /// within its sentence, a subordinator comes before any finite verb ("Ik weet dat ik haar
        /// opbel"). "dat", "die" and "wat" followed by a noun are determiners, not subordinators.
        func isVerbFinal(_ index: Int) -> Bool {
            var i = index - 1
            while i >= 0 {
                let token = page.tokens[i]
                if !token.isWord {
                    if token.text.contains(where: { ".!?;:\n".contains($0) }) { return false }
                    i -= 1
                    continue
                }
                let w = word(i)
                if SeparableVerbDetector.subordinators.contains(w) {
                    if ["dat", "die", "wat", "welke"].contains(w), let next = nextWord(i), isNounOnly(next) {
                        i -= 1
                        continue
                    }
                    return true
                }
                if finiteVerbLemma(i) != nil { return clauseFinalAfterSubordinator(index) }
                i -= 1
            }
            return false
        }

        /// A verb ending its clause, with a subordinator earlier in the sentence: nested clauses
        /// put other finite verbs in between ("dat vrouwen die hetzelfde overkomt financieel bijstaat").
        func clauseFinalAfterSubordinator(_ index: Int) -> Bool {
            if let next = nextWord(index) {
                let w = word(next)
                guard SeparableVerbDetector.coordinators.contains(w) || SeparableVerbDetector.subordinators.contains(w)
                else { return false }
            }
            var i = index - 1
            while i >= 0 {
                let token = page.tokens[i]
                if !token.isWord, token.text.contains(where: { ".!?;\n".contains($0) }) { return false }
                if token.isWord, ["dat", "omdat", "als", "wanneer", "toen", "terwijl", "voordat", "nadat",
                                  "zodat", "hoewel", "indien", "doordat", "die"].contains(word(i)) {
                    return true
                }
                i -= 1
            }
            return false
        }

        /// Whether an R-word ("er", "daar", "waar", …) occurs in `clause` before `index`.
        func hasRWord(in clause: [Int], before index: Int) -> Bool {
            rWord(in: clause, before: index) != nil
        }

        /// The R-word in `clause` before `index`, preferring a stressed one (daar, waar, hier).
        func rWord(in clause: [Int], before index: Int) -> String? {
            let found = clause.filter { $0 < index && SeparableVerbDetector.rWords.contains(word($0)) }.map(word(_:))
            return found.first { $0 != "er" && $0 != "d'r" } ?? found.first
        }

        /// Whether a circumposition opener for the word at `particle` occurs in `clause` before it,
        /// after `start` ("tot nu toe", "naar de deur toe").
        /// Only openers a few words back count ("tot nu toe", "naar de deur toe", "van het begin af"),
        /// and not capitalized ones mid-sentence, which are names ("Van Hanegem").
        func closesCircumposition(_ particle: Int, in clause: [Int], after start: Int) -> Bool {
            guard let openers = SeparableVerbDetector.circumpositions[word(particle)],
                  let position = clause.firstIndex(of: particle) else { return false }
            let window = clause[max(0, position - 4)..<position]
            return window.contains { index in
                index > start && openers.contains(word(index))
                    && (page.tokens[index].text.first?.isLowercase == true || isFirstWordOfSentence(index))
            }
        }

        /// Whether an R-word stands within a few words before the particle: "er iets aan te doen",
        /// "waar het publiek niets mee te maken heeft".
        func hasNearbyRWord(in clause: [Int], before particle: Int) -> Bool {
            guard let position = clause.firstIndex(of: particle) else { return false }
            return clause[max(0, position - 4)..<position].contains { SeparableVerbDetector.rWords.contains(word($0)) }
        }

        /// The particle follows a determiner or a preposition, so it's a noun or part of a
        /// prepositional phrase: "de weg", "op weg", "in stand", "naar binnen".
        func followsDeterminerOrPreposition(_ particle: Int) -> Bool {
            guard let previous = previousWord(particle) else { return false }
            let w = word(previous)
            if ["de", "een", "deze", "dit", "elke", "ieder", "iedere", "geen", "mijn", "jouw", "uw",
                "onze", "zo'n", "welk"].contains(w) { return true }
            if ["en", "of"].contains(w), let before = previousWord(previous),
               SeparableVerbDetector.particleLike.contains(word(before)) {
                return true   // "op en neer", "heen en weer"
            }
            return (SeparableVerbDetector.prepositions.contains(w) || isPreposition(previous))
                && !SeparableVerbDetector.rWords.contains(w)
        }

        /// A quotation mark right after the particle opens a quoted word: "synoniem voor "armoede"".
        func isFollowedByQuote(_ index: Int) -> Bool {
            var i = index + 1
            while i < page.tokens.count, !page.tokens[i].isWord {
                if page.tokens[i].text.contains(where: { "\"“”'‘’«»".contains($0) }) {
                    // An opening quote has a word after it before the sentence ends.
                    var j = i + 1
                    while j < page.tokens.count, !page.tokens[j].isWord {
                        if page.tokens[j].text.contains(where: { ".!?\n".contains($0) }) { return false }
                        j += 1
                    }
                    return j < page.tokens.count
                }
                if page.tokens[i].text.contains(where: { ".!?;:\n".contains($0) }) { return false }
                i += 1
            }
            return false
        }

        /// "stemden voor en tegen", "vijf voor en twee na": the particle is coordinated with another.
        func isCoordinatedParticle(_ index: Int) -> Bool {
            var i = index + 1
            var words: [String] = []
            while i < page.tokens.count, words.count < 3 {
                if page.tokens[i].isWord { words.append(word(i)) }
                else if page.tokens[i].text.contains(where: { ".!?;\n".contains($0) }) { break }
                i += 1
            }
            guard let first = words.first, ["en", "of"].contains(first) else { return false }
            return words.dropFirst().contains(where: SeparableVerbDetector.particleLike.contains)
        }

        /// A word whose preferred reading is a non-finite verb (infinitive or participle).
        func isPreferredNonFiniteVerb(_ index: Int) -> Bool {
            guard let lemma = preferredVerbLemma(index) else { return false }
            return analyses(index).contains { analysis in
                analysis.entry.pos == .verb && analysis.entry.lemma.lowercased() == lemma
                    && (analysis.features.isEmpty || analysis.features.contains("infinitive")
                        || analysis.features.contains("participle"))
            }
        }

        static func isFinite(_ features: String) -> Bool {
            if features.contains("participle") { return false }
            // "" (the lemma itself, = infinitive = present plural) and "infinitive" double as
            // present plural ("Wij bellen haar op").
            return true
        }

        func isNonFiniteVerb(_ index: Int) -> Bool {
            analyses(index).contains { analysis in
                analysis.entry.pos == .verb
                    && (analysis.features.isEmpty || analysis.features.contains("infinitive")
                        || analysis.features.contains("participle"))
            }
        }

        /// A word whose readings are all verbs (so "trek" and "beeld", also nouns, aren't).
        func isVerbOnly(_ index: Int) -> Bool {
            let all = analyses(index)
            return !all.isEmpty && all.allSatisfy { $0.entry.pos == .verb }
        }

        /// A word that can only be a noun or adjective.
        func isNounOnly(_ index: Int) -> Bool {
            let all = analyses(index)
            return !all.isEmpty && all.allSatisfy { [.noun, .adj, .name].contains($0.entry.pos) }
        }

        func isPreposition(_ index: Int) -> Bool {
            guard let best = analyses(index).first else { return false }
            return best.entry.pos == .prep
        }

        // MARK: te-infinitive

        func teInfinitive(around index: Int) -> SeparableVerbMatch? {
            // Candidate (particle, te, verb) triples that include `index`.
            for particleIndex in [index, previousWord(index), previousWord(previousWord(index))].compactMap({ $0 }) {
                guard let teIndex = nextWord(particleIndex), word(teIndex) == "te",
                      let verbIndex = nextWord(teIndex),
                      [particleIndex, teIndex, verbIndex].contains(index) else { continue }
                // Only adjacent words count (no punctuation in between).
                guard adjacent(particleIndex, teIndex), adjacent(teIndex, verbIndex) else { continue }
                let particle = word(particleIndex)
                // "om te komen" is the complementizer; "niemand om mee te spelen" strands "mee".
                if particle == "om" { continue }
                if let before = previousWord(particleIndex), word(before) == "om" { continue }
                // "over te nemen maatregelen" is attributive: the "particle" is a preposition.
                if let next = nextWord(verbIndex), isNounOnly(next) { continue }
                if let clause = clause(containing: particleIndex) {
                    // "er iets aan te doen", "waar het niets mee te maken heeft": a stranded preposition.
                    if hasNearbyRWord(in: clause, before: particleIndex) { continue }
                    // "met alle winden mee te waaien".
                    if closesCircumposition(particleIndex, in: clause, after: -1) { continue }
                }
                // "de op te bellen klant" is attributive; a preposition before is fine ("door op te bellen").
                if let before = previousWord(particleIndex), SeparableVerbDetector.determiners.contains(word(before)) { continue }
                for analysis in verbAnalyses(verbIndex)
                where analysis.features.isEmpty || analysis.features.contains("infinitive") {
                    let base = analysis.entry.lemma.lowercased()
                    if SeparableVerbDetector.excludedBaseVerbs.contains(base) { continue }
                    if let entry = separableEntry(particle: particle, baseVerb: base) {
                        let confidence: SeparableVerbMatch.Confidence =
                            SeparableVerbDetector.doubtfulBaseVerbs.contains(base) ? .suggestion : .high
                        return SeparableVerbMatch(entry: entry, verbTokenIndex: verbIndex,
                                                  particleTokenIndex: particleIndex, confidence: confidence)
                    }
                }
            }
            return nil
        }

        func nextWord(_ index: Int?) -> Int? {
            guard let index else { return nil }
            var i = index + 1
            while i < page.tokens.count {
                if page.tokens[i].isWord { return i }
                if breaksClause(i) { return nil }
                i += 1
            }
            return nil
        }

        func previousWord(_ index: Int?) -> Int? {
            guard let index else { return nil }
            var i = index - 1
            while i >= 0 {
                if page.tokens[i].isWord { return i }
                if breaksClause(i) { return nil }
                i -= 1
            }
            return nil
        }

        /// Two word tokens separated only by whitespace.
        func adjacent(_ a: Int, _ b: Int) -> Bool {
            guard a < b else { return false }
            return (a + 1..<b).allSatisfy { page.tokens[$0].text.allSatisfy(\.isWhitespace) }
        }

        // MARK: Split form

        /// The separable verb formed by the finite verb at `verbIndex` and a particle to its right
        /// in `clause`.
        func splitMatch(verbAt verbIndex: Int, in clause: [Int]) -> SeparableVerbMatch? {
            guard let position = clause.firstIndex(of: verbIndex),
                  finiteVerbPosition(in: clause) == position,
                  let base = finiteVerbLemma(verbIndex) ?? (position == 0 ? finiteVerbLemma(verbIndex, allowBareImperative: true) : nil),
                  !SeparableVerbDetector.excludedBaseVerbs.contains(base) else { return nil }
            let rest = Array(clause[(position + 1)...])
            // Candidate particles from right to left; the rightmost valid one wins.
            for (offset, particleIndex) in rest.enumerated().reversed() {
                let particle = word(particleIndex)
                guard let entry = separableEntry(particle: particle, baseVerb: base) else { continue }
                let after = Array(rest[(offset + 1)...])
                guard let placement = particlePlacement(after, particle: particleIndex) else { continue }
                if followsDeterminerOrPreposition(particleIndex) { continue }
                if closesCircumposition(particleIndex, in: clause, after: verbIndex) { continue }
                if isFollowedByQuote(particleIndex) || isCoordinatedParticle(particleIndex) { continue }
                var confidence: SeparableVerbMatch.Confidence = placement == .final ? .high : .suggestion
                if let rWord = rWord(in: clause, before: particleIndex) {
                    // "daar heeft hij voor gezorgd": the particle is the R-word's stranded preposition.
                    guard after.isEmpty else { continue }
                    // "Waar staat VN voor?", "daar hebben we geen geld voor": a stressed R-word
                    // takes the preposition. Unstressed "er" often goes with a separable verb ("Je
                    // ziet er goed uit", "Ik kwam er achter"), so that's offered as a suggestion.
                    if ["daar", "waar", "hier"].contains(rWord), SeparableVerbDetector.prepositions.contains(particle) {
                        continue
                    }
                    confidence = .suggestion
                }
                if SeparableVerbDetector.doubtfulBaseVerbs.contains(base) { confidence = .suggestion }
                return SeparableVerbMatch(entry: entry, verbTokenIndex: verbIndex,
                                          particleTokenIndex: particleIndex, confidence: confidence)
            }
            return nil
        }

        /// The position in `clause` of its finite verb: the first word that is likely a finite verb
        /// (`finiteVerbLemma`) and doesn't follow a determiner ("de bel" is a noun) or "te" ("te
        /// wensen" is an infinitive).
        func finiteVerbPosition(in clause: [Int]) -> Int? {
            for (position, index) in clause.enumerated() {
                if position > 0 {
                    let previous = word(clause[position - 1])
                    if previous == "te" || SeparableVerbDetector.determiners.contains(previous) { continue }
                }
                if finiteVerbLemma(index) != nil { return position }
            }
            if let first = clause.first, finiteVerbLemma(first, allowBareImperative: true) != nil { return 0 }
            return nil
        }

        /// A particle directly followed by the clause-final verb cluster, combining with one of its verbs.
        func clusterMatch(particleAt particleIndex: Int, in clause: [Int]) -> SeparableVerbMatch? {
            guard let position = clause.firstIndex(of: particleIndex) else { return nil }
            let after = Array(clause[(position + 1)...])
            guard !after.isEmpty, after.count <= 3, adjacent(particleIndex, after[0]),
                  after.allSatisfy({ isVerbOnly($0) }) else { return nil }
            // "er vele uren aan besteed", "in stand gehouden", "van de weg gereden".
            if hasRWord(in: clause, before: particleIndex) || followsDeterminerOrPreposition(particleIndex)
                || closesCircumposition(particleIndex, in: clause, after: -1) {
                return nil
            }
            let particle = word(particleIndex)
            for verbIndex in after.reversed() {
                for analysis in verbAnalyses(verbIndex) where !analysis.features.contains("present participle") {
                    let base = analysis.entry.lemma.lowercased()
                    if SeparableVerbDetector.excludedBaseVerbs.contains(base) { continue }
                    if let entry = separableEntry(particle: particle, baseVerb: base) {
                        let confidence: SeparableVerbMatch.Confidence =
                            SeparableVerbDetector.doubtfulBaseVerbs.contains(base) ? .suggestion : .high
                        return SeparableVerbMatch(entry: entry, verbTokenIndex: verbIndex,
                                                  particleTokenIndex: particleIndex, confidence: confidence)
                    }
                }
            }
            return nil
        }

        enum Placement { case final, beforeExtension }

        /// Where the particle sits: `.final` when it ends the clause or only non-finite verbs follow
        /// ("Ik ben haar vergeten op te bellen" aside); `.beforeExtension` when an extraposed clause
        /// or prepositional phrase follows ("kondigde aan dat …", "stelt voor om …", "doet mee aan
        /// …"); nil when anything else follows (a determiner, noun or pronoun: "op straat").
        func particlePlacement(_ after: [Int], particle: Int) -> Placement? {
            // "denken aan:" introduces a list; the particle is a stranded preposition.
            if after.isEmpty, particle + 1 < page.tokens.count,
               page.tokens[particle + 1].text.trimmingCharacters(in: .whitespaces).hasPrefix(":") {
                return nil
            }
            guard let next = after.first else { return .final }
            if after.allSatisfy(isPreferredNonFiniteVerb) { return .final }
            let nextWord = word(next)
            if SeparableVerbDetector.extrapositionOpeners.contains(nextWord) {
                // "dat" as a determiner ("op dat moment") isn't a clause opener.
                if nextWord == "dat", let afterOpener = self.nextWord(next), isNounOnly(afterOpener) { return nil }
                // "om" opens an infinitive clause only with "te" soon after.
                if nextWord == "om" {
                    let window = after.dropFirst().prefix(6)
                    guard window.contains(where: { word($0) == "te" }) else { return nil }
                }
                return .beforeExtension
            }
            return isPreposition(next) && !isNonFiniteVerb(next) ? .beforeExtension : nil
        }
    }
}
