import Foundation

/// An idiom found around a tapped word: "Zijn dood **heeft** mogelijk **te maken** met …".
nonisolated struct IdiomMatch: Sendable, Hashable {
    var idiom: Idiom
    /// Token indices of the idiom's words on the page, in text order.
    var tokenIndices: [Int]
    /// Every idiom token lies inside the selection (the learner selected the whole idiom, or more).
    var coversSelection: Bool = false
    /// Every selected word token belongs to the idiom (the learner selected part or all of it, nothing else).
    var selectionIsInsideIdiom: Bool = true
}

/// Finds Dutch verb idioms (the lexicon's `idiom` table) in the clause around a tapped word.
///
/// Candidates are the idioms indexed under the tapped word's lemmas. An idiom matches when every one
/// of its words appears in the tapped word's clause, in any order (Dutch moves the verb: "te maken
/// hebben" also reads "heeft … te maken"), each on its own token:
/// - the idiom's verb by lemma ("heeft" → hebben); a separable verb either joined or split into its
///   base verb and particle ("liet … te wensen over" → overlaten);
/// - function words (te, de, het, met, op, …) by spelling;
/// - other words by spelling or shared lemma ("munten" → munt);
/// - the placeholders iemand, iets and zich are optional, and a possessive placeholder ("zijn best
///   doen") matches any possessive.
/// The tapped word must be one of the idiom's words. The idiom with the most words wins.
nonisolated enum IdiomDetector {
    static let placeholders: Set<String> = ["iemand", "iets", "zich", "iemands", "ergens"]
    static let possessives: Set<String> = [
        "zijn", "haar", "hun", "mijn", "jouw", "je", "uw", "onze", "ons", "z'n", "d'r", "m'n",
    ]
    /// Verbs in so many idioms that they can't anchor one on their own.
    static let hubVerbs: Set<String> = [
        "hebben", "zijn", "gaan", "komen", "doen", "worden", "zullen", "kunnen", "moeten", "mogen",
        "willen", "weten", "zeggen", "laten", "staan", "krijgen", "geven", "houden", "zien",
    ]
    static let functionWords: Set<String> = [
        "te", "de", "het", "een", "met", "van", "in", "op", "aan", "voor", "om", "uit", "bij", "naar",
        "over", "tot", "door", "onder", "tegen", "na", "af", "toe", "mee", "er", "niet", "geen", "en",
        "of", "als", "dan", "zo", "ook", "nog", "wel", "al", "maar", "dat", "die", "dit", "deze",
    ]

    /// The idiom the word token at `tokenIndex` belongs to, if any.
    static func match(for tokenIndex: Int, in page: ReaderPage, lexicon: any Lexicon) -> IdiomMatch? {
        match(for: tokenIndex...tokenIndex, in: page, lexicon: lexicon)
    }

    /// The idiom overlapping the selected token range: the selection may cover part of the idiom,
    /// all of it, or extend beyond it. Candidates come from every content word in the range, each
    /// verified against that word's clause. Prefers the idiom overlapping the most selected words,
    /// then the longer idiom, then the more frequent one.
    static func match(for range: ClosedRange<Int>, in page: ReaderPage, lexicon: any Lexicon) -> IdiomMatch? {
        let selectedWords = range.filter { page.tokens.indices.contains($0) && page.tokens[$0].isWord }
        guard !selectedWords.isEmpty else { return nil }
        var matchers: [Int: Matcher] = [:]
        var tried = Set<String>()
        var best: (match: IdiomMatch, overlap: Int)?
        for index in selectedWords {
            guard let clause = SeparableVerbDetector.clause(containing: index, in: page, lexicon: lexicon),
                  clause.count >= 2, let clauseStart = clause.first else { continue }
            let matcher = matchers[clauseStart] ?? Matcher(page: page, lexicon: lexicon, clause: clause)
            matchers[clauseStart] = matcher
            for key in matcher.candidates(index) + [matcher.word(index)] {
                for idiom in lexicon.idioms(containing: key) where tried.insert("\(idiom.id)@\(clauseStart)").inserted {
                    guard let tokens = matcher.match(idiom) else { continue }
                    let overlap = tokens.filter(range.contains).count
                    guard overlap > 0 else { continue }
                    if let current = best {
                        let better = overlap > current.overlap
                            || (overlap == current.overlap && tokens.count > current.match.tokenIndices.count)
                            || (overlap == current.overlap && tokens.count == current.match.tokenIndices.count
                                && idiom.frequency > current.match.idiom.frequency)
                        if !better { continue }
                    }
                    let idiomTokens = Set(tokens)
                    let result = IdiomMatch(idiom: idiom, tokenIndices: tokens,
                                            coversSelection: tokens.allSatisfy(range.contains),
                                            selectionIsInsideIdiom: selectedWords.allSatisfy(idiomTokens.contains))
                    best = (result, overlap)
                }
            }
        }
        return best?.match
    }

    private struct Matcher {
        let page: ReaderPage
        let lexicon: any Lexicon
        let clause: [Int]
        /// Lemma candidates of each clause token, computed once.
        let lemmas: [Int: Set<String>]
        /// Each clause token's preferred lemma.
        let topLemma: [Int: String]

        init(page: ReaderPage, lexicon: any Lexicon, clause: [Int]) {
            self.page = page
            self.lexicon = lexicon
            self.clause = clause
            var lemmas: [Int: Set<String>] = [:]
            var topLemma: [Int: String] = [:]
            var previous: String?
            for index in clause {
                let text = page.tokens[index].text
                let candidates = Lemmatizer.lemmaCandidates(of: text, cue: Lemmatizer.cue(after: previous), lexicon: lexicon)
                lemmas[index] = Set(candidates)
                topLemma[index] = candidates.first
                previous = text.lowercased()
            }
            self.lemmas = lemmas
            self.topLemma = topLemma
        }

        func word(_ index: Int) -> String { page.tokens[index].text.lowercased() }

        func candidates(_ index: Int) -> [String] {
            Lemmatizer.lemmaCandidates(of: page.tokens[index].text, lexicon: lexicon)
        }

        /// The idiom's token indices in text order, or nil when it doesn't occur in the clause.
        ///
        /// Fixed expressions without a verb ("in verband met", "nu eenmaal") must occur word for word,
        /// in order, as a contiguous run. In a verb idiom the other words form a contiguous run in
        /// phrase order ("te maken", "aan de orde", "over de streep") and the verb may stand anywhere
        /// in the clause ("heeft … te maken", "trek je … over de streep"). An idiom needs at least
        /// one anchor word that isn't a function word or a very common verb, so "het gaat" and
        /// "weet je" don't count.
        func match(_ idiom: Idiom) -> [Int]? {
            let verb = idiom.verbLemma?.lowercased()
            var block: [String] = []
            var hasVerb = false
            for raw in idiom.words {
                let w = raw.lowercased()
                if IdiomDetector.placeholders.contains(w) { continue }
                if w == verb, !hasVerb { hasVerb = true; continue }
                block.append(w)
            }
            func isHub(_ w: String) -> Bool {
                IdiomDetector.hubVerbs.contains(w)
                    || IdiomDetector.hubVerbs.contains(Lemmatizer.lemmaCandidates(of: w, lexicon: lexicon).first ?? w)
            }
            let anchors = block.filter { !IdiomDetector.functionWords.contains($0) && !isHub($0) }
                + (hasVerb && !IdiomDetector.hubVerbs.contains(verb ?? "") ? [verb ?? ""] : [])
            guard !anchors.isEmpty, block.count + (hasVerb ? 1 : 0) >= 2 else { return nil }

            // The contiguous run of the non-verb words.
            var blockTokens: [Int]?
            if !block.isEmpty {
                for start in clause.indices where start + block.count <= clause.count {
                    let candidate = Array(clause[start..<(start + block.count)])
                    if zip(block, candidate).allSatisfy({ matches($0, token: $1, exact: !hasVerb) }) {
                        blockTokens = candidate
                        break
                    }
                }
                guard blockTokens != nil else { return nil }
            }
            var used = Set(blockTokens ?? [])
            if hasVerb, let verb {
                guard let verbTokens = matchVerb(verb, excluding: used) else { return nil }
                used.formUnion(verbTokens)
            }
            return used.sorted()
        }

        /// Whether the idiom word `w` is the word at `token`: function words and fixed expressions by
        /// spelling; other words of a verb idiom also by lemma ("munten" → munt), and a possessive
        /// placeholder by any possessive.
        func matches(_ w: String, token: Int, exact: Bool) -> Bool {
            let text = word(token)
            if text == w { return true }
            if exact || IdiomDetector.functionWords.contains(w) { return false }
            if IdiomDetector.possessives.contains(w) { return IdiomDetector.possessives.contains(text) }
            guard w.count >= 4, let tokenLemmas = lemmas[token] else { return false }
            let wordLemma = Lemmatizer.lemmaCandidates(of: w, lexicon: lexicon).first ?? w
            return tokenLemmas.contains(wordLemma) || tokenLemmas.contains(w)
        }

        /// The token(s) of the idiom's verb: one joined form, or a separable verb's base verb plus particle.
        func matchVerb(_ verb: String, excluding used: Set<Int>) -> [Int]? {
            // The verb's token must read as that verb first: "de zorg voor" isn't "zorgen voor".
            if let joined = clause.first(where: { !used.contains($0) && topLemma[$0] == verb }) {
                return [joined]
            }
            guard let entry = lexicon.entries(lemma: verb).first(where: { $0.pos == .verb && $0.isSeparable }),
                  let particle = entry.separableParticle?.lowercased(),
                  let base = entry.baseVerb?.lowercased() else { return nil }
            guard let baseToken = clause.first(where: { !used.contains($0) && topLemma[$0] == base }),
                  let particleToken = clause.first(where: { !used.contains($0) && $0 > baseToken && word($0) == particle })
            else { return nil }
            return [baseToken, particleToken]
        }
    }
}
