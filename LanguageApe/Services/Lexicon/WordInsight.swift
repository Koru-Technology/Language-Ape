import Foundation

/// What the popover shows about a selected Dutch word beyond its translation: its dictionary
/// entry (de/het, plural, verb forms), a split separable verb or idiom it belongs to, its compound
/// parts, and a de/het rule of thumb. Pure data; built by `WordInsightBuilder`.
///
/// `reading` says which of these the popover is currently translating: the tapped word itself, the
/// separable verb it's part of ("belt … op" → opbellen) or the idiom around it. The reader switches
/// readings in place; everything else stays the same.
/// A separable verb found inside a multi-word selection or sentence, listed under its translation:
/// "klaar te spelen → klaarspelen: to manage to get done". Apple's sentence translation sometimes
/// misreads these, so the learner sees the right piece even when the sentence translation is off.
nonisolated struct KeyPhrase: Sendable, Hashable {
    /// The words as they appear on the page: "klaar te spelen", "belt … op", "opgebeld".
    var text: String
    /// The dictionary form: "klaarspelen".
    var headword: String
    /// Short English meaning from the lexicon.
    var meaning: String?
    var tokenIndices: [Int]

    /// "klaar te spelen → klaarspelen: to manage to get done"
    var displayText: String {
        let head = text.lowercased() == headword.lowercased() ? headword : "\(text) → \(headword)"
        guard let meaning, !meaning.isEmpty else { return head }
        return "\(head): \(meaning)"
    }
}

nonisolated struct WordInsight: Sendable, Hashable {
    enum Reading: Sendable, Hashable {
        /// The tapped word on its own.
        case word
        /// The separable verb the word is part of (`separable`).
        case separable
        /// The idiom the word is part of (`idiom`).
        case idiom
    }

    /// The selected word as it appears on the page ("huizen").
    var word: String
    /// The best dictionary entry for the word, if the lexicon knows it.
    var entry: LexiconEntry?
    /// What the word is relative to `entry` ("plural", "past participle"); "" for the lemma itself.
    var features: String = ""
    /// The noun's articles, preferred first. From `entry`, or from a compound's head.
    var articles: [Article] = []
    /// True when `articles` is inferred (from a compound's head or a rule) rather than listed.
    var articleIsGuess = false
    /// A separable verb the word is part of, split across the clause ("bel … op") or joined.
    var separable: SeparableVerbMatch?
    /// The separable verb's two parts as they appear on the page ("bel", "op"), for the suggestion.
    var separableVerbText: String?
    var separableParticleText: String?
    /// Compound parts, for words the lexicon doesn't list.
    var compound: CompoundSplit?
    /// A de/het rule of thumb that applies to this noun and agrees with its article.
    var hint: ArticleRule?
    /// An idiom the word is part of ("heeft … te maken met").
    var idiom: IdiomMatch?
    /// What the popover is translating right now.
    var reading: Reading = .word
    /// Multi-word selections: separable verbs inside the selection (the idiom has its own line).
    var keyPhrases: [KeyPhrase] = []

    /// True when the learner typed the word with the popover's pencil, rather than selecting it on the page.
    var isTyped = false

    /// Whether there's anything to show.
    var isEmpty: Bool {
        entry == nil && separable == nil && compound == nil && articles.isEmpty && idiom == nil && keyPhrases.isEmpty
    }

    /// The entry the headword and attribution describe in the current reading.
    var shownEntry: LexiconEntry? {
        switch reading {
        case .word: entry
        case .separable: separable?.entry ?? entry
        case .idiom: nil
        }
    }

    /// The entry the attribution link points to.
    var attributedEntry: LexiconEntry? {
        switch reading {
        case .word: entry ?? compound?.head
        case .separable: separable?.entry ?? entry
        case .idiom: nil
        }
    }

    /// The Wiktionary page for whatever the popover shows. Nil for curated idioms, which have no
    /// Wiktionary page (empty `wiktionaryTitle`): they get no Wiktionary attribution.
    var attributionURL: URL? {
        if reading == .idiom {
            guard let idiom = idiom?.idiom, !idiom.wiktionaryTitle.isEmpty else { return nil }
            return idiom.wiktionaryURL
        }
        return attributedEntry?.wiktionaryURL
    }

    /// A split separable verb ("bel … op"), as opposed to a joined form ("opgebeld").
    var isSplitSeparable: Bool {
        guard let separable, let particle = separable.particleTokenIndex else { return false }
        return particle != separable.verbTokenIndex
    }

    /// Whether the idiom covers the separable verb's words ("liet … te wensen over"): the idiom
    /// then explains them, so the separable verb is neither applied nor offered.
    var idiomExplainsSeparable: Bool {
        guard let idiom, let separable else { return false }
        let covered = Set(idiom.tokenIndices)
        return covered.contains(separable.verbTokenIndex)
            || separable.particleTokenIndex.map(covered.contains) == true
    }

    /// Whether a split separable verb can be shown at all (not explained away by an idiom).
    var offersSeparable: Bool { isSplitSeparable && !idiomExplainsSeparable }

    /// Whether the reader should start in the separable reading: a confident split match.
    var separableAppliesByDefault: Bool { offersSeparable && separable?.confidence == .high }

    /// The token indices to highlight together with the selection in the current reading.
    var linkedTokens: Set<Int> {
        switch reading {
        case .word:
            return []
        case .separable:
            guard let separable else { return [] }
            return Set([separable.verbTokenIndex] + [separable.particleTokenIndex].compactMap { $0 })
        case .idiom:
            return Set(idiom?.tokenIndices ?? [])
        }
    }
}

/// Builds a `WordInsight` for a selection on a `ReaderPage`. The lexicon and the detectors are
/// injectable so the rules can be unit-tested with an `InMemoryLexicon`.
nonisolated struct WordInsightBuilder: Sendable {
    typealias SeparableDetector = @Sendable (_ tokenIndex: Int, _ page: ReaderPage, _ lexicon: any Lexicon) -> SeparableVerbMatch?
    typealias Splitter = @Sendable (_ word: String, _ lexicon: any Lexicon) -> CompoundSplit?
    /// Finds an idiom overlapping a selected token range (one word or a drag).
    typealias IdiomFinder = @Sendable (_ range: ClosedRange<Int>, _ page: ReaderPage, _ lexicon: any Lexicon) -> IdiomMatch?

    /// Rules below this precision are never shown.
    static let minimumHintPrecision = 0.95
    /// Rules at or above this precision may be phrased as "always".
    static let alwaysPrecision = 0.99

    var lexicon: any Lexicon
    var detectSeparable: SeparableDetector
    var splitCompound: Splitter
    var detectIdiom: IdiomFinder

    init(lexicon: any Lexicon = LexiconStore.shared,
         detectSeparable: @escaping SeparableDetector = { SeparableVerbDetector.match(for: $0, in: $1, lexicon: $2) },
         splitCompound: @escaping Splitter = { CompoundSplitter.split($0, lexicon: $1) },
         detectIdiom: @escaping IdiomFinder = WordInsightBuilder.findIdiom) {
        self.lexicon = lexicon
        self.detectSeparable = detectSeparable
        self.splitCompound = splitCompound
        self.detectIdiom = detectIdiom
    }

    /// The idiom overlapping `range` (a tapped word or a dragged phrase).
    static func findIdiom(_ range: ClosedRange<Int>, in page: ReaderPage, lexicon: any Lexicon) -> IdiomMatch? {
        IdiomDetector.match(for: range, in: page, lexicon: lexicon)
    }

    /// The insight for text the learner typed with the popover's pencil: the lexicon entry for a
    /// single word (or its compound parts), no page context. Phrases get an empty, typed insight.
    func insight(forTyped text: String) -> WordInsight {
        var insight = WordInsight(word: text)
        insight.isTyped = true
        guard !text.contains(where: \.isWhitespace) else { return insight }
        if let best = Self.bestAnalysis(lexicon.analyses(of: text), determiner: nil) {
            insight.entry = best.entry
            insight.features = best.features
            insight.articles = best.entry.articles
        } else if let split = splitCompound(text, lexicon), split.parts.count > 1 {
            insight.compound = split
            if let head = split.head, head.pos == .noun, !head.articles.isEmpty {
                insight.articles = head.articles
                insight.articleIsGuess = true
            }
        }
        if insight.entry?.pos == .noun || (insight.entry == nil && !insight.articles.isEmpty) {
            insight.hint = Self.hint(for: insight.entry?.lemma ?? text, articles: insight.articles,
                                     rules: lexicon.articleRules)
        }
        return insight
    }

    /// The insight for a selected token range. A single word gets the full insight; a multi-word
    /// selection (a drag) only gets the idiom it overlaps, if any.
    func insight(for range: ClosedRange<Int>, in page: ReaderPage) -> WordInsight? {
        guard page.tokens.indices.contains(range.lowerBound), page.tokens.indices.contains(range.upperBound) else {
            return nil
        }
        guard range.lowerBound == range.upperBound else { return phraseInsight(for: range, in: page) }
        let index = range.lowerBound
        let token = page.tokens[index]
        guard token.isWord else { return nil }

        var insight = WordInsight(word: token.text)
        if let match = detectSeparable(index, page, lexicon) {
            insight.separable = match
            if page.tokens.indices.contains(match.verbTokenIndex) {
                insight.separableVerbText = page.tokens[match.verbTokenIndex].text
            }
            if let particle = match.particleTokenIndex, page.tokens.indices.contains(particle) {
                insight.separableParticleText = page.tokens[particle].text
            }
        }

        let determiner = Self.determiner(before: index, in: page)
        let analyses = lexicon.analyses(of: token.text)
        if let best = Self.bestAnalysis(analyses, determiner: determiner) {
            insight.entry = best.entry
            insight.features = best.features
            insight.articles = best.entry.articles
        } else if let split = splitCompound(token.text, lexicon), split.parts.count > 1 {
            insight.compound = split
            if let head = split.head, head.pos == .noun, !head.articles.isEmpty {
                insight.articles = head.articles
                insight.articleIsGuess = true
            }
        }

        let isNoun = insight.entry?.pos == .noun || (insight.entry == nil && !insight.articles.isEmpty)
        if isNoun {
            let lemma = insight.entry?.lemma ?? token.text
            insight.hint = Self.hint(for: lemma, articles: insight.articles, rules: lexicon.articleRules)
        }
        if let idiom = detectIdiom(range, page, lexicon), idiom.tokenIndices.contains(index) {
            insight.idiom = idiom
        }
        if insight.separableAppliesByDefault { insight.reading = .separable }
        return insight.isEmpty ? nil : insight
    }

    /// A multi-word selection's insight: the idiom it overlaps and the separable verbs inside it
    /// (no grammar line).
    private func phraseInsight(for range: ClosedRange<Int>, in page: ReaderPage) -> WordInsight? {
        var insight = WordInsight(word: page.text(for: range))
        if let idiom = detectIdiom(range, page, lexicon), idiom.tokenIndices.contains(where: range.contains) {
            insight.idiom = idiom
        }
        insight.keyPhrases = keyPhrases(in: range, page: page, excluding: insight.idiom)
        return insight.isEmpty ? nil : insight
    }

    /// Confidently detected separable verbs whose verb part lies in `range`, once each, in text
    /// order. Verbs whose words belong to `idiom` are left out: the idiom explains them.
    func keyPhrases(in range: ClosedRange<Int>, page: ReaderPage, excluding idiom: IdiomMatch? = nil) -> [KeyPhrase] {
        let idiomTokens = Set(idiom?.tokenIndices ?? [])
        var seen = Set<String>()
        var result: [KeyPhrase] = []
        for index in range where page.tokens.indices.contains(index) && page.tokens[index].isWord {
            guard let match = detectSeparable(index, page, lexicon), match.confidence == .high,
                  match.verbTokenIndex == index else { continue }
            let tokens = [match.verbTokenIndex] + [match.particleTokenIndex].compactMap { $0 }
            guard !tokens.contains(where: idiomTokens.contains),
                  seen.insert(match.entry.lemma.lowercased()).inserted else { continue }
            result.append(KeyPhrase(text: Self.phraseText(tokens: tokens, in: page),
                                    headword: match.entry.lemma,
                                    meaning: match.entry.gloss.map(WordInsight.shortMeaning),
                                    tokenIndices: tokens.sorted()))
        }
        return result
    }

    /// "klaar te spelen" when the parts are close together (particle before the verb), else "belt … op".
    static func phraseText(tokens: [Int], in page: ReaderPage) -> String {
        let sorted = tokens.sorted()
        guard let first = sorted.first, let last = sorted.last else { return "" }
        if sorted.count == 1 { return page.tokens[first].text }
        let wordsBetween = (first...last).filter { page.tokens[$0].isWord }.count - sorted.count
        if wordsBetween <= 1 { return page.text(for: first...last) }
        return sorted.map { page.tokens[$0].text }.joined(separator: " … ")
    }

    /// The key phrases of the sentence containing token `index`, for the sentence translation.
    func sentenceKeyPhrases(around index: Int, in page: ReaderPage) -> [KeyPhrase] {
        guard let paragraph = page.paragraphs.first(where: { $0.contains(index) }),
              let sentence = ReaderAccessibility.sentences(of: page, tokenIndices: paragraph)
                .first(where: { $0.contains(index) }) else { return [] }
        let idiom = detectIdiom(sentence, page, lexicon)
        return keyPhrases(in: sentence, page: page, excluding: idiom)
    }

    // MARK: - Rules

    /// "de", "het" or "een" (and demonstratives) right before the word, skipping adjectives is not
    /// attempted: only the immediately preceding word counts.
    static func determiner(before index: Int, in page: ReaderPage) -> String? {
        var i = index - 1
        while i >= 0 {
            let token = page.tokens[i]
            if token.isWord { return token.text.lowercased() }
            // Stop at sentence punctuation; whitespace and quotes are skipped.
            if token.text.contains(where: { ".!?;:".contains($0) }) { return nil }
            i -= 1
        }
        return nil
    }

    /// The analysis to show. Analyses come most frequent first. After a determiner, a noun is
    /// preferred, and among nouns with different articles the one the determiner agrees with.
    static func bestAnalysis(_ analyses: [Analysis], determiner: String?) -> Analysis? {
        guard let first = analyses.first else { return nil }
        guard let determiner else { return first }
        let nouns = analyses.filter { $0.entry.pos == .noun }
        guard !nouns.isEmpty else { return first }
        let wanted: Article? = switch determiner {
        case "het", "dit", "dat", "'t": .het
        case "de", "deze", "die": .de
        default: nil
        }
        if let wanted {
            // "het" only marks a singular het-noun; "de" also comes before every plural.
            if let match = nouns.first(where: { $0.entry.articles.first == wanted && !$0.features.contains("plural") }) {
                return match
            }
            if wanted == .het, let match = nouns.first(where: { $0.entry.articles.contains(.het) }) {
                return match
            }
        }
        let determiners: Set<String> = ["de", "het", "een", "dit", "dat", "deze", "die", "'t", "mijn", "jouw",
                                        "zijn", "haar", "ons", "onze", "jullie", "hun", "uw", "geen", "elk", "elke"]
        return determiners.contains(determiner) ? nouns[0] : first
    }

    /// The most specific rule (longest pattern) that matches `lemma`, is precise enough, and agrees
    /// with the noun's article. With unknown articles, any matching rule is shown as the guess's basis.
    static func hint(for lemma: String, articles: [Article], rules: [ArticleRule]) -> ArticleRule? {
        rules
            .filter { $0.precision >= minimumHintPrecision && $0.matches(lemma) }
            .filter { articles.isEmpty || articles.first == $0.article }
            .max { a, b in
                let la = a.pattern.filter { $0 != "*" }.count, lb = b.pattern.filter { $0 != "*" }.count
                return la != lb ? la < lb : a.precision < b.precision
            }
    }

    /// Learner-facing wording for a rule, "always" only when it's nearly exceptionless.
    static func hintText(for rule: ArticleRule) -> String {
        let core = rule.pattern.filter { $0 != "*" }
        let subject: String
        if rule.id == "diminutive" || (rule.pattern.hasPrefix("*") && ["je", "tje", "pje", "kje", "etje"].contains(core)) {
            subject = "Diminutives (-\(core))"
        } else if rule.pattern.hasPrefix("*") && !rule.pattern.hasSuffix("*") {
            subject = "Nouns ending in -\(core)"
        } else if rule.pattern.hasSuffix("*") && !rule.pattern.hasPrefix("*") {
            subject = "Nouns starting with \(core)-"
        } else {
            return rule.description
        }
        let degree = rule.precision >= alwaysPrecision ? "always" : "usually"
        return "\(subject) are \(degree) \(rule.article.rawValue)."
    }
}

// MARK: - Display text

extension WordInsight {
    /// The noun line: "het huis · huizen · huisje" (article handled separately for styling).
    var nounParts: [String] {
        guard let entry = shownEntry, entry.pos == .noun else { return [] }
        return [entry.lemma, entry.plural, entry.diminutive].compactMap { $0 }
    }

    /// The articles to show in the current reading (only the word reading of a noun has any).
    var shownArticles: [Article] { reading == .word ? articles : [] }

    /// Verb principal parts: "lopen · liep · gelopen · zijn". Separable past forms read "belde op".
    var verbParts: [String] {
        guard let entry = shownEntry, entry.pos == .verb else { return [] }
        var parts = [entry.lemma]
        if let past = entry.pastSingular { parts.append(Self.separatedPast(past, particle: entry.separableParticle)) }
        if let participle = entry.pastParticiple { parts.append(participle) }
        if let auxiliary = entry.auxiliaries.first { parts.append(auxiliary) }
        return parts
    }

    /// "opbelde" → "belde op"; "belde" → "belde op"; non-separable unchanged.
    static func separatedPast(_ past: String, particle: String?) -> String {
        guard let particle, !particle.isEmpty else { return past }
        if past.hasSuffix(" \(particle)") { return past }
        if past.hasPrefix(particle), past.count > particle.count {
            return "\(past.dropFirst(particle.count)) \(particle)"
        }
        return "\(past) \(particle)"
    }

    /// The dictionary form for words that aren't nouns or verbs, when it differs from the word ("grote" → "groot").
    var lemmaNote: String? {
        guard reading == .word, let entry, entry.pos != .noun, entry.pos != .verb,
              entry.lemma.lowercased() != word.lowercased() else { return nil }
        return entry.lemma
    }

    /// "bel … op → opbellen?": offered in the word reading for a split separable verb that wasn't
    /// applied by default (low confidence). A confident match the user switched away from gets
    /// `separableToggleText` instead.
    var separableSuggestion: String? {
        guard reading == .word, offersSeparable, separable?.confidence == .suggestion,
              let separable, let verb = separableVerbText, let particle = separableParticleText else { return nil }
        return "\(verb) … \(particle) → \(separable.entry.lemma)?"
    }

    /// The in-place switch between the separable verb and the tapped word:
    /// "Showing opbellen · Show belt only" in the separable reading, "Show as opbellen" in the word
    /// reading of a confident match.
    var separableToggleText: String? {
        guard offersSeparable, let separable else { return nil }
        switch reading {
        case .separable:
            return "Showing \(separable.entry.lemma) · Show \(word) only"
        case .word where separable.confidence == .high:
            return "Show as \(separable.entry.lemma)"
        default:
            return nil
        }
    }

    /// "Idiom: te maken hebben met — to have to do with", or the way back in the idiom reading.
    var idiomLineText: String? {
        guard let idiom else { return nil }
        switch reading {
        case .idiom: return word.contains(" ") ? "Show “\(word)” only" : "Show \(word) only"
        case .word, .separable: return "Idiom: \(idiom.idiom.phrase) — \(idiom.idiom.gloss)"
        }
    }

    /// The dictionary meaning under Apple's translation of a single word (word and separable
    /// readings): "to shine; to appear, to seem". Apple translates a tapped word without its
    /// sentence, so the dictionary's senses help pick the right one.
    var meaningText: String? {
        guard reading != .idiom, let gloss = shownEntry?.gloss, !gloss.isEmpty else { return nil }
        return Self.shortMeaning(gloss)
    }

    /// The first two senses of a gloss, at most about 90 characters.
    nonisolated static func shortMeaning(_ gloss: String) -> String {
        let senses = gloss.components(separatedBy: "; ").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var text = senses.prefix(2).joined(separator: "; ")
        if text.count > 90 {
            text = String(text.prefix(89)).trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) + "…"
        }
        return text
    }

    /// "gemeente + belasting + aanslag"
    var compoundText: String? {
        guard let compound, compound.parts.count > 1 else { return nil }
        return compound.parts.joined(separator: " + ")
    }
}
