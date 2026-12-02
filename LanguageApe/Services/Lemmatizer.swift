import Foundation

/// A saved word or phrase as the reader matches it: its text, its stored dictionary form
/// (space-separated per word; empty for words saved before lemmas existed) and the sentence it
/// was saved from, used to work out the dictionary form when `lemma` is empty.
nonisolated struct SavedTerm: Hashable, Sendable, ExpressibleByStringLiteral {
    var term: String
    var lemma: String
    var context: String

    init(term: String, lemma: String = "", context: String = "") {
        self.term = term
        self.lemma = lemma
        self.context = context
    }

    init(stringLiteral value: String) {
        self.init(term: value)
    }
}

/// Dictionary forms ("lemmas") of Dutch words, from the bundled `Lexicon`, so a saved word is
/// recognised in every form: saving "lopen" also highlights "loopt", "liep" and "gelopen", and
/// saving "molen" highlights "molens".
///
/// - A word in the lexicon can have several readings ("regels": the noun *regel*, or the verb
///   *regelen*). They're ranked by frequency plus a few Dutch priors (see `rank`), which lift
///   context-free accuracy on UD Dutch-Alpino content words from 0.884 to 0.920. Two cheap context
///   rules come on top: after an article, possessive or demonstrative the noun reading wins (a
///   singular one after "het"/"een"/"dit"); after "te" or a modal verb the infinitive wins.
/// - A word missing from the lexicon goes through, in order: the lexicon's learned suffix rules
///   (only accepted when they produce a known lemma), a scan for the longest known head word
///   ("gemeentebelastingen" → "gemeente" + "belasting"), the compound splitter, and finally the
///   lowercased word.
///
/// Matching: a page word matches a saved word when ANY of its candidate lemmas equals the saved
/// word's lemma. Lemmas are lowercased.
nonisolated enum Lemmatizer {
    // MARK: - Page tokens

    /// Candidate lemmas of every word token, preferred first (nil for spaces and punctuation).
    static func lemmaCandidates(for tokens: [Token], lexicon: any Lexicon = LexiconStore.shared) -> [[String]?] {
        var cache: [String: [String]] = [:]
        var previousWord: String?
        return tokens.map { token in
            guard token.isWord else {
                // Punctuation ends the context a cue word gives ("de. Regels" isn't "de regels").
                if token.text.contains(where: { !$0.isWhitespace }) { previousWord = nil }
                return nil
            }
            let cue = cue(after: previousWord)
            let key = "\(cue.rawValue)|\(token.text)"
            let candidates = cache[key] ?? lemmaCandidates(of: token.text, cue: cue, lexicon: lexicon)
            cache[key] = candidates
            previousWord = token.text.lowercased()
            return candidates
        }
    }

    /// The preferred lemma of every word token (nil for spaces and punctuation).
    static func matchKeys(for tokens: [Token], in text: String,
                          lexicon: any Lexicon = LexiconStore.shared) -> [String?] {
        lemmaCandidates(for: tokens, lexicon: lexicon).map { $0?.first }
    }

    // MARK: - Single words

    /// What the word before a token says about it.
    enum Cue: String, Sendable {
        case none, noun, singularNoun, infinitive
    }

    /// Candidate lemmas of `word`, lowercased, preferred first. Never empty for a non-empty word.
    static func lemmaCandidates(of word: String, cue: Cue = .none, priors: Bool = true,
                                lexicon: any Lexicon = LexiconStore.shared) -> [String] {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let analyses = rank(lexicon.analyses(of: trimmed), cue: cue, priors: priors)
        guard !analyses.isEmpty else { return [unknownLemma(of: trimmed, lexicon: lexicon)] }
        var result: [String] = []
        for analysis in analyses {
            let lemma = normalize(analysis.entry.lemma)
            if !result.contains(lemma) { result.append(lemma) }
        }
        return result
    }

    /// The preferred lemma of a single word, without context.
    static func matchKey(_ word: String, lexicon: any Lexicon = LexiconStore.shared) -> String {
        lemmaCandidates(of: word, lexicon: lexicon).first ?? normalize(word)
    }

    // MARK: - Saved terms

    /// The dictionary form of `term`, one lemma per word, separated by spaces. Worked out inside
    /// `context` when the term appears there, since a word's lemma can depend on its use
    /// ("de regels" → "regel", "te regelen" → "regelen").
    static func lemma(of term: String, context: String, lexicon: any Lexicon = LexiconStore.shared) -> String {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let source: String
        let range: Range<String.Index>
        if let found = context.range(of: trimmed, options: [.caseInsensitive]) {
            source = context
            range = found
        } else {
            source = trimmed
            range = trimmed.startIndex..<trimmed.endIndex
        }
        let tokens = Tokenizer.tokenize(source)
        let candidates = lemmaCandidates(for: tokens, lexicon: lexicon)
        return tokens.indices
            .filter { tokens[$0].isWord && tokens[$0].range.lowerBound >= range.lowerBound
                && tokens[$0].range.upperBound <= range.upperBound }
            .compactMap { candidates[$0]?.first }
            .joined(separator: " ")
    }

    /// The lemma keys of a saved term's words.
    ///
    /// Uses the stored `lemma` when every word of it is a lemma the lexicon knows. Otherwise (words
    /// saved before the lexicon existed stored surface forms like "huizen", or nothing at all) the
    /// lemma is worked out again from the term and its context.
    static func matchKeys(for saved: SavedTerm, lexicon: any Lexicon = LexiconStore.shared) -> [String] {
        let stored = saved.lemma.split(separator: " ").map { normalize(String($0)) }
        if !stored.isEmpty, stored.allSatisfy({ !lexicon.entries(lemma: $0).isEmpty }) {
            return stored
        }
        let fresh = lemma(of: saved.term, context: saved.context, lexicon: lexicon)
            .split(separator: " ").map(String.init)
        return fresh.isEmpty ? stored : fresh
    }

    // MARK: - Ranking

    /// Words after which a noun reading is preferred ("de regels", "mijn huis").
    nonisolated static let nounCues: Set<String> = [
        "de", "mijn", "m'n", "jouw", "uw", "zijn", "z'n", "haar", "ons", "onze", "hun", "deze",
        "die", "elke", "iedere", "geen", "welke",
    ]

    /// Words after which a singular noun reading is preferred ("het kussen", "een huis").
    nonisolated static let singularNounCues: Set<String> = [
        "het", "een", "'n", "dit", "elk", "ieder", "welk",
    ]

    /// Words after which an infinitive reading is preferred ("te kussen", "wil lopen").
    nonisolated static let infinitiveCues: Set<String> = [
        "te", "kan", "kun", "kunt", "kunnen", "kon", "konden", "wil", "wilt", "willen", "wilde",
        "wilden", "moet", "moeten", "moest", "moesten", "mag", "mogen", "mocht", "mochten", "zal",
        "zult", "zullen", "zou", "zouden", "ga", "gaat", "gaan", "ging", "gingen", "laat", "laten",
        "liet", "lieten",
    ]

    static func cue(after previousWord: String?) -> Cue {
        guard let previousWord else { return .none }
        if singularNounCues.contains(previousWord) { return .singularNoun }
        if nounCues.contains(previousWord) { return .noun }
        if infinitiveCues.contains(previousWord) { return .infinitive }
        return .none
    }

    /// Orders readings best first. The lexicon's frequency is the base score, adjusted by a few
    /// Dutch-specific priors:
    /// - a word that is the entry's own dictionary form gets a bonus ("weten" the verb, not the
    ///   plural of the noun "weet"; "zorg" the noun);
    /// - a reading that is only a bare verb stem (ik-form or imperative) loses to a noun that is
    ///   spelled the same ("werk", "week");
    /// - partitive ("iets ouders") and present-participle readings are rare and lose ground;
    /// - the most common verbs win over nouns spelled like their forms ("wil", "staat", "kan");
    /// - capitalized entries (names, demonyms) lose to ordinary words spelled the same;
    /// - a diminutive reading loses to any other reading ("meisjes" is *meisje*, not *meid*).
    /// Then readings that fit `cue` move to the front.
    /// `priors: false` ranks by frequency alone (used to measure what the priors add).
    static func rank(_ analyses: [Analysis], cue: Cue, priors: Bool = true) -> [Analysis] {
        var featuresByEntry: [Int: [String]] = [:]
        for analysis in analyses { featuresByEntry[analysis.entry.id, default: []].append(analysis.features) }
        func score(_ analysis: Analysis) -> Double {
            var score = analysis.entry.frequency
            guard priors else { return score }
            let features = featuresByEntry[analysis.entry.id] ?? []
            if features.contains(where: { $0.isEmpty || $0 == "infinitive" }) { score += Weights.dictionaryForm }
            if analysis.entry.pos == .verb, features.allSatisfy(stemFeatures.contains) { score -= Weights.bareStem }
            if analysis.features.contains("partitive") { score -= Weights.partitive }
            if analysis.features == "present participle" { score -= Weights.presentParticiple }
            if analysis.entry.pos == .verb, coreVerbs.contains(analysis.entry.lemma.lowercased()) {
                score += Weights.coreVerb
            }
            // Capitalized entries are names and demonyms ("Nederlandse", a Dutch woman); in running
            // text the same letters are far more often an ordinary word (the adjective "Nederlands").
            if analysis.entry.pos == .noun || analysis.entry.pos == .name,
               let first = analysis.entry.lemma.first, first.isUppercase {
                score -= Weights.capitalizedEntry
            }
            return score
        }
        var ranked = analyses.enumerated()
            .map { (offset: $0.offset, analysis: $0.element, score: score($0.element)) }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.offset < $1.offset }
            .map(\.analysis)
        ranked = preferring(ranked) { !$0.features.contains("diminutive") }
        switch cue {
        case .none:
            break
        case .noun:
            ranked = preferring(ranked) { $0.entry.pos == .noun }
        case .singularNoun:
            ranked = preferring(ranked) { $0.entry.pos == .noun }
            ranked = preferring(ranked) { $0.entry.pos == .noun && !$0.features.contains("plural") }
        case .infinitive:
            ranked = preferring(ranked) {
                $0.entry.pos == .verb && ($0.features.isEmpty || $0.features.contains("infinitive"))
            }
        }
        return ranked
    }

    /// Score adjustments, in Zipf units (1.0 = ten times as frequent). Tuned on the UD Dutch-Alpino
    /// dev split; see LemmaAccuracyTests.
    enum Weights {
        static let dictionaryForm = 0.5
        static let bareStem = 1.0
        static let partitive = 1.0
        static let presentParticiple = 0.5
        static let coreVerb = 1.0
        static let capitalizedEntry = 1.0
    }

    /// Verb forms that are just the stem: "werk" (ik werk / werk!), which nouns often share.
    nonisolated static let stemFeatures: Set<String> = ["present 1sg", "present 2sg", "imperative"]

    /// Very common verbs whose forms are almost always verbs in running text, even where a noun
    /// shares the spelling ("wil", "staat", "kan", "was").
    nonisolated static let coreVerbs: Set<String> = [
        "zijn", "hebben", "worden", "kunnen", "willen", "moeten", "mogen", "zullen", "gaan", "staan",
        "komen", "doen", "laten", "zien", "weten", "liggen", "zitten", "krijgen", "geven", "maken",
    ]

    /// Stable partition: elements satisfying `fits` first. Unchanged when none do.
    private static func preferring(_ analyses: [Analysis], _ fits: (Analysis) -> Bool) -> [Analysis] {
        guard analyses.contains(where: fits) else { return analyses }
        return analyses.filter(fits) + analyses.filter { !fits($0) }
    }

    // MARK: - Unknown words

    /// Best guess at the lemma of a word the lexicon doesn't list.
    static func unknownLemma(of word: String, lexicon: any Lexicon) -> String {
        let lower = normalize(word)
        // 1. A learned suffix rewrite that lands on a known lemma ("fietsende" → "fietsen").
        for rule in lexicon.suffixRules(for: lower) {
            let candidate = String(lower.dropLast(rule.suffix.count)) + rule.replacement
            if candidate != lower, !lexicon.entries(lemma: candidate).isEmpty { return candidate }
        }
        // 2. The longest known word at the end, i.e. the compound's head: keep the modifiers and
        //    lemmatize the head, preferring a noun reading ("gemeentebelastingen" → "belastingen"
        //    → "gemeentebelasting"). Heads shorter than 4 letters are too often spurious.
        let characters = Array(lower)
        let minimumPrefix = 3, minimumHead = 4
        if characters.count >= minimumPrefix + minimumHead {
            for start in minimumPrefix...(characters.count - minimumHead) {
                let head = String(characters[start...])
                guard let analysis = rank(lexicon.analyses(of: head), cue: .noun).first else { continue }
                return String(characters[..<start]) + normalize(analysis.entry.lemma)
            }
        }
        // 3. The compound splitter, for words whose head the scan didn't find.
        if let split = CompoundSplitter.split(word, lexicon: lexicon),
           split.parts.count > 1, let headPart = split.parts.last, headPart.count >= minimumHead,
           let head = rank(lexicon.analyses(of: headPart), cue: .noun).first?.entry ?? split.head {
            return String(lower.dropLast(headPart.count)) + normalize(head.lemma)
        }
        return lower
    }

    static func normalize(_ word: String) -> String {
        word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping
    }
}
