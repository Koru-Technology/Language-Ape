import Foundation

// The Dutch lexicon: what the app knows about a Dutch word beyond its translation.
// Data comes from the bundled `lexicon.sqlite` (built by tools/lexicon, schema in
// tools/lexicon/schema.sql, licensed CC BY-SA 4.0). Code reads it only through `Lexicon`.

nonisolated enum PartOfSpeech: String, Sendable, Hashable, CaseIterable {
    case noun, verb, adj, adv, pron, det, prep, conj, num, intj, name, particle, other
}

nonisolated enum Article: String, Sendable, Hashable, CaseIterable {
    case de, het
}

/// One dictionary entry (a `lemma` row): word + part of speech + etymology.
nonisolated struct LexiconEntry: Sendable, Hashable, Identifiable {
    var id: Int
    var lemma: String
    var pos: PartOfSpeech
    /// Nouns only. Preferred first; two values mean both articles are correct.
    var articles: [Article] = []
    var plural: String?
    var diminutive: String?
    /// Separable verbs: the particle ("op") and the base verb ("bellen").
    var separableParticle: String?
    var baseVerb: String?
    /// Verbs: "hebben" and/or "zijn", preferred first.
    var auxiliaries: [String] = []
    var pastSingular: String?
    var pastPlural: String?
    var pastParticiple: String?
    var verbClass: String?
    /// Short English gloss, senses joined with "; ".
    var gloss: String?
    /// Zipf frequency (log10 occurrences per billion words); 0 when unknown.
    var frequency: Double = 0
    /// Wiktionary page title, for the attribution link.
    var wiktionaryTitle: String

    var isSeparable: Bool { separableParticle != nil }

    var wiktionaryURL: URL? {
        var components = URLComponents(string: "https://en.wiktionary.org/wiki/")
        components?.path += wiktionaryTitle
        components?.fragment = "Dutch"
        return components?.url
    }
}

/// A form found in the lexicon: which entry it belongs to and what it is ("plural", "past participle").
nonisolated struct Analysis: Sendable, Hashable {
    var entry: LexiconEntry
    /// Space-separated FEATS tokens from schema.sql; "" for the lemma itself.
    var features: String
}

/// A de/het rule of thumb, with its precision measured over the lexicon.
nonisolated struct ArticleRule: Sendable, Hashable, Identifiable {
    var id: String
    /// Glob over the lowercased lemma: "*je", "*heid", "ge*".
    var pattern: String
    var article: Article
    var precision: Double
    var support: Int
    var description: String

    func matches(_ word: String) -> Bool {
        let word = word.lowercased()
        switch (pattern.hasPrefix("*"), pattern.hasSuffix("*")) {
        case (true, false): return word.hasSuffix(pattern.dropFirst())
        case (false, true): return word.hasPrefix(pattern.dropLast())
        case (true, true): return word.contains(pattern.dropFirst().dropLast())
        case (false, false): return word == pattern
        }
    }
}

/// A Dutch verb idiom or fixed expression ("te maken hebben met" → "to have to do with").
nonisolated struct Idiom: Sendable, Hashable, Identifiable {
    var id: Int
    /// Dictionary form: "te maken hebben met".
    var phrase: String
    /// The idiom's verb lemma ("hebben"; a separable verb as a whole: "overlaten"), if any.
    var verbLemma: String?
    /// The phrase's words, lowercased.
    var words: [String]
    /// Short English meaning.
    var gloss: String
    var frequency: Double = 0
    var wiktionaryTitle: String

    var wiktionaryURL: URL? {
        var components = URLComponents(string: "https://en.wiktionary.org/wiki/")
        components?.path += wiktionaryTitle
        components?.fragment = "Dutch"
        return components?.url
    }
}

/// Where a lexicon's data came from, for the Credits screen and attribution.
nonisolated struct LexiconSource: Sendable, Hashable, Identifiable {
    var id: Int
    var name: String
    var url: URL?
    var version: String
    var license: String
    var licenseURL: URL?
    var attribution: String
    var modificationNote: String
}

/// Read-only access to the Dutch lexicon. Implementations must be safe to call from any thread.
nonisolated protocol Lexicon: Sendable {
    /// Every entry `form` can belong to, most frequent entry first. `form` is matched lowercased.
    func analyses(of form: String) -> [Analysis]
    /// Entries whose dictionary form is `lemma` (case-insensitive), most frequent first.
    func entries(lemma: String) -> [LexiconEntry]
    /// The separable-verb particles that combine with `baseVerb` ("bellen" → ["op", "aan", "uit", ...]).
    func separableParticles(forBaseVerb baseVerb: String) -> [String]
    /// Whether `lemma` is a verb that looks separable but isn't ("voorkómen", "ondernemen").
    func isInseparable(_ lemma: String) -> Bool
    /// Learned suffix rewrites for unknown words, most specific (longest suffix) first.
    func suffixRules(for form: String) -> [(suffix: String, replacement: String, pos: PartOfSpeech)]
    /// Idioms indexed under the content-word lemma `lemma` ("maken" → "te maken hebben met").
    func idioms(containing lemma: String) -> [Idiom]
    /// de/het rules of thumb with measured precision.
    var articleRules: [ArticleRule] { get }
    /// Data sources and licences.
    var sources: [LexiconSource] { get }
}

extension Lexicon {
    nonisolated func contains(_ form: String) -> Bool { !analyses(of: form).isEmpty }
}

/// A lexicon built from values in memory, for tests and previews.
nonisolated struct InMemoryLexicon: Lexicon {
    var entries: [LexiconEntry]
    /// Form (any case) → (entry id, features). Each entry's own lemma is added automatically.
    var forms: [(form: String, entryID: Int, features: String)]
    var inseparable: Set<String> = []
    var rules: [(suffix: String, replacement: String, pos: PartOfSpeech)] = []
    var articleRules: [ArticleRule] = []
    var sources: [LexiconSource] = []
    /// Idioms with the content-word lemmas they're indexed under.
    var idiomIndex: [(idiom: Idiom, keys: [String])] = []

    init(entries: [LexiconEntry] = [],
         forms: [(form: String, entryID: Int, features: String)] = [],
         inseparable: Set<String> = [],
         rules: [(suffix: String, replacement: String, pos: PartOfSpeech)] = [],
         articleRules: [ArticleRule] = [],
         sources: [LexiconSource] = [],
         idiomIndex: [(idiom: Idiom, keys: [String])] = []) {
        self.entries = entries
        self.forms = forms
        self.inseparable = inseparable
        self.rules = rules
        self.articleRules = articleRules
        self.sources = sources
        self.idiomIndex = idiomIndex
    }

    func analyses(of form: String) -> [Analysis] {
        let key = Self.normalize(form)
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var result: [Analysis] = entries
            .filter { Self.normalize($0.lemma) == key }
            .map { Analysis(entry: $0, features: "") }
        for item in forms where Self.normalize(item.form) == key {
            if let entry = byID[item.entryID],
               !result.contains(where: { $0.entry.id == entry.id && $0.features == item.features }) {
                result.append(Analysis(entry: entry, features: item.features))
            }
        }
        return result.sorted { $0.entry.frequency > $1.entry.frequency }
    }

    func entries(lemma: String) -> [LexiconEntry] {
        entries.filter { $0.lemma.lowercased() == lemma.lowercased() }.sorted { $0.frequency > $1.frequency }
    }

    func separableParticles(forBaseVerb baseVerb: String) -> [String] {
        entries.filter { $0.baseVerb?.lowercased() == baseVerb.lowercased() }.compactMap(\.separableParticle)
    }

    func isInseparable(_ lemma: String) -> Bool { inseparable.contains(lemma.lowercased()) }

    func idioms(containing lemma: String) -> [Idiom] {
        idiomIndex.filter { $0.keys.contains(lemma.lowercased()) }.map(\.idiom)
    }

    func suffixRules(for form: String) -> [(suffix: String, replacement: String, pos: PartOfSpeech)] {
        let form = form.lowercased()
        return rules.filter { form.hasSuffix($0.suffix) }.sorted { $0.suffix.count > $1.suffix.count }
    }

    static func normalize(_ form: String) -> String {
        form.lowercased().precomposedStringWithCanonicalMapping
    }
}

/// The app's lexicon: the bundled SQLite database, or an empty lexicon if it's missing.
nonisolated enum LexiconStore {
    static let shared: any Lexicon = SQLiteLexicon.bundled() ?? InMemoryLexicon()
}
