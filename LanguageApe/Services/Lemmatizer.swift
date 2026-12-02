import Foundation
import NaturalLanguage
import Synchronization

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

/// Dictionary forms ("lemmas") of words, so a saved word is recognised in every form:
/// saving "comer" also highlights "comió", and saving "lopen" also highlights "loopt" and "liep".
///
/// Language support (checked on iOS/macOS 26):
/// - Spanish: `NLTagger`'s `.lemma` scheme, after its assets are downloaded (requested on first use).
///   Until then words match only in the form they were saved.
/// - Dutch: `NLTagger` lists `.lemma` but returns no lemmas, so `DutchStemmer` (suffix rules plus
///   a table of common irregular verbs) supplies the match key. An `NLTagger` lemma, when one
///   appears, goes through the same stemmer, so keys stay consistent across devices.
/// - Japanese: no lemma support. The tokenizer already splits inflections off verb stems
///   (食べ|ます, 食べ|た), so surface matching covers most forms.
///
/// Two words match when their `matchKey`s are equal.
nonisolated enum Lemmatizer {
    // MARK: - Page tokens

    /// The match key of every word token (nil for spaces and punctuation), computed in one pass.
    static func matchKeys(for tokens: [Token], in text: String, language: StudyLanguage) -> [String?] {
        let lemmas = taggedLemmas(in: text, language: language)
        return tokens.map { token in
            guard token.isWord else { return nil }
            return matchKey(lemmas[token.range.lowerBound] ?? token.text, language: language)
        }
    }

    // MARK: - Saved terms

    /// The dictionary form of `term`, one lemma per word, separated by spaces. Worked out inside
    /// `context` when the term appears there, since a word's lemma depends on its use
    /// ("como" is "comer" in "yo como", but stays "como" in "como tú").
    static func lemma(of term: String, context: String, language: StudyLanguage) -> String {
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
        let lemmas = taggedLemmas(in: source, language: language)
        let words = Tokenizer.tokenize(source, language: language)
            .filter { $0.isWord && $0.range.lowerBound >= range.lowerBound && $0.range.upperBound <= range.upperBound }
        return words
            .map { word in
                let lemma = lemmas[word.range.lowerBound] ?? word.text
                return language == .dutch ? DutchStemmer.infinitive(of: lemma) ?? lemma.lowercased() : lemma.lowercased()
            }
            .joined(separator: " ")
    }

    /// The match keys of a saved term's words. Cached, because the reader re-matches every saved
    /// word whenever the saved list changes.
    static func matchKeys(for saved: SavedTerm, language: StudyLanguage) -> [String] {
        let cacheKey = "\(language.code)\u{1}\(saved.term)\u{1}\(saved.lemma)\u{1}\(saved.context)"
        if let cached = termCache.withLock({ $0[cacheKey] }) { return cached }
        let lemma = saved.lemma.isEmpty ? lemma(of: saved.term, context: saved.context, language: language) : saved.lemma
        let keys = lemma.split(separator: " ").map { matchKey(String($0), language: language) }
        termCache.withLock { cache in
            if cache.count > 5_000 { cache.removeAll() }
            cache[cacheKey] = keys
        }
        return keys
    }

    // MARK: - Keys

    /// The normalized form two words must share to count as the same word.
    static func matchKey(_ word: String, language: StudyLanguage) -> String {
        switch language {
        case .spanish: word.lowercased()
        case .dutch: DutchStemmer.key(word)
        case .japanese: word
        }
    }

    // MARK: - NLTagger

    /// `NLTagger` lemmas keyed by each word's start index. Empty for languages without lemmas.
    static func taggedLemmas(in text: String, language: StudyLanguage) -> [String.Index: String] {
        guard language != .japanese, !text.isEmpty else { return [:] }
        requestAssetsOnce(for: language)
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = text
        tagger.setLanguage(NLLanguage(language.code), range: text.startIndex..<text.endIndex)
        var result: [String.Index: String] = [:]
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lemma,
                             options: [.omitWhitespace, .omitPunctuation]) { tag, range in
            if let lemma = tag?.rawValue, !lemma.isEmpty { result[range.lowerBound] = lemma }
            return true
        }
        return result
    }

    /// Download the tagger's lemma model for `language` if the system doesn't have it yet.
    /// Best effort and asynchronous; highlights improve from the next page build.
    static func requestAssetsOnce(for language: StudyLanguage) {
        let isNew = requested.withLock { $0.insert(language).inserted }
        guard isNew else { return }
        NLTagger.requestAssets(for: NLLanguage(language.code), tagScheme: .lemma) { _, _ in }
    }

    /// Wait for the lemma model of `language`, giving up after `timeout` (the iOS Simulator may
    /// never finish the download). For tests, which need deterministic lemmas.
    static func prepare(_ language: StudyLanguage, timeout: Duration = .seconds(15)) async {
        guard language != .japanese else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = ResumeOnce(continuation)
            NLTagger.requestAssets(for: NLLanguage(language.code), tagScheme: .lemma) { _, _ in once.resume() }
            Task {
                try? await Task.sleep(for: timeout)
                once.resume()
            }
        }
    }

    private final class ResumeOnce: Sendable {
        private let continuation: Mutex<CheckedContinuation<Void, Never>?>
        init(_ continuation: CheckedContinuation<Void, Never>) { self.continuation = Mutex(continuation) }
        func resume() { continuation.withLock { $0.take() }?.resume() }
    }

    private static let termCache = Mutex<[String: [String]]>([:])
    private static let requested = Mutex<Set<StudyLanguage>>([])
}

/// A cheap Dutch normalizer: maps inflected forms of a word to one key, so "loopt", "liep",
/// "lopen" and "gelopen" all become "lop", and "huis"/"huizen" become "huiz".
/// It's a matching key, not a real dictionary form, and it conflates some unrelated words.
/// Separable verbs ("belt … op") aren't handled.
nonisolated enum DutchStemmer {
    static func key(_ word: String) -> String {
        var w = word.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        for suffix in ["'s", "’s"] where w.hasSuffix(suffix) && w.count > suffix.count + 1 {
            w.removeLast(suffix.count)
        }
        if let infinitive = irregular[w] { w = infinitive }
        guard w.count > 2 else { return w }
        var chars = Array(w)

        // Regular participles: gewerkt → werkt, gehoord → hoord.
        if chars.count >= 7, w.hasPrefix("ge"), chars.last == "t" || chars.last == "d" {
            chars.removeFirst(2)
        }
        // Inflection: -en (plural, infinitive), -e (adjective, past tense), -els/-ers plural s.
        if chars.count >= 4, chars.suffix(2) == ["e", "n"], !isVowel(chars[chars.count - 3]) {
            chars.removeLast(2)
        } else if chars.count >= 3, chars.last == "e", endsInConsonantOrGlide(chars.dropLast()) {
            chars.removeLast()
        } else if chars.count >= 5, chars.last == "s", ["el", "er"].contains(String(chars.suffix(3).prefix(2))) {
            chars.removeLast()
        }
        // Verb endings and final devoicing: loopt → loop, werkt → werk, woond → woon, hond → hon.
        if chars.count >= 4, chars.last == "t" || chars.last == "d", !isVowel(chars[chars.count - 2]) {
            chars.removeLast()
        }
        // Spelling: katt → kat, loop → lop (open/closed syllable), leef → lev, huis → huiz.
        if chars.count >= 3, chars[chars.count - 1] == chars[chars.count - 2], !isVowel(chars[chars.count - 1]) {
            chars.removeLast()
        }
        if chars.count >= 4, !isVowel(chars[chars.count - 1]),
           chars[chars.count - 2] == chars[chars.count - 3], "aeou".contains(chars[chars.count - 2]),
           !isVowel(chars[chars.count - 4]) {
            chars.remove(at: chars.count - 2)
        }
        if chars.count >= 3 {
            if chars.last == "f" { chars[chars.count - 1] = "v" }
            else if chars.last == "s" { chars[chars.count - 1] = "z" }
        }
        return String(chars)
    }

    /// The infinitive of an irregular verb form ("liep" → "lopen"), if it's in the table.
    static func infinitive(of word: String) -> String? {
        irregular[word.lowercased()]
    }

    private static func isVowel(_ c: Character) -> Bool { "aeiouy".contains(c) }

    /// True when the stem before a final -e ends in a consonant or a diphthong like "ooi"/"aai"/"ui".
    private static func endsInConsonantOrGlide(_ stem: ArraySlice<Character>) -> Bool {
        guard let last = stem.last else { return false }
        if !isVowel(last) { return true }
        let tail = String(stem.suffix(2))
        return ["oi", "ai", "ui"].contains(tail)
    }

    /// Common irregular and strong verbs: infinitive → its irregular forms.
    /// Forms that are also everyday nouns ("reden", "sloten") are left out.
    private static let irregular: [String: String] = {
        let table: [String: [String]] = [
            "zijn": ["ben", "bent", "is", "was", "waren", "geweest"],
            "hebben": ["heb", "hebt", "heeft", "had", "hadden", "gehad"],
            "kunnen": ["kan", "kunt", "kon", "konden", "gekund"],
            "willen": ["wil", "wilt", "wilde", "wilden", "wou", "wouden", "gewild"],
            "zullen": ["zal", "zult", "zou", "zouden"],
            "mogen": ["mag", "mocht", "mochten", "gemogen"],
            "moeten": ["moet", "moest", "moesten", "gemoeten"],
            "gaan": ["ga", "gaat", "ging", "gingen", "gegaan"],
            "staan": ["sta", "staat", "stond", "stonden", "gestaan"],
            "slaan": ["sla", "slaat", "sloeg", "sloegen", "geslagen"],
            "doen": ["doe", "doet", "deed", "deden", "gedaan"],
            "zien": ["zie", "ziet", "zag", "zagen", "gezien"],
            "komen": ["kom", "komt", "kwam", "kwamen", "gekomen"],
            "lopen": ["liep", "liepen", "gelopen"],
            "eten": ["eet", "at", "aten", "gegeten"],
            "drinken": ["dronk", "dronken", "gedronken"],
            "nemen": ["neem", "neemt", "nam", "namen", "genomen"],
            "geven": ["gaf", "gaven", "gegeven"],
            "krijgen": ["kreeg", "kregen", "gekregen"],
            "blijven": ["bleef", "bleven", "gebleven"],
            "schrijven": ["schreef", "schreven", "geschreven"],
            "lezen": ["las", "lazen", "gelezen"],
            "spreken": ["sprak", "spraken", "gesproken"],
            "zeggen": ["zei", "zeiden", "gezegd"],
            "vragen": ["vroeg", "vroegen", "gevraagd"],
            "denken": ["dacht", "dachten", "gedacht"],
            "brengen": ["bracht", "brachten", "gebracht"],
            "kopen": ["kocht", "kochten", "gekocht"],
            "zoeken": ["zocht", "zochten", "gezocht"],
            "weten": ["weet", "wist", "wisten", "geweten"],
            "vinden": ["vond", "vonden", "gevonden"],
            "helpen": ["hielp", "hielpen", "geholpen"],
            "beginnen": ["begon", "begonnen"],
            "worden": ["word", "wordt", "werd", "werden", "geworden"],
            "houden": ["hield", "hielden", "gehouden"],
            "vallen": ["viel", "vielen", "gevallen"],
            "laten": ["liet", "lieten", "gelaten"],
            "slapen": ["sliep", "sliepen", "geslapen"],
            "roepen": ["riep", "riepen", "geroepen"],
            "hangen": ["hing", "hingen", "gehangen"],
            "vangen": ["ving", "vingen", "gevangen"],
            "ontvangen": ["ontving", "ontvingen"],
            "zitten": ["zat", "zaten", "gezeten"],
            "liggen": ["lag", "lagen", "gelegen"],
            "rijden": ["reed", "gereden"],
            "kijken": ["keek", "keken", "gekeken"],
            "lijken": ["leek", "leken", "geleken"],
            "vliegen": ["vloog", "vlogen", "gevlogen"],
            "zingen": ["zong", "zongen", "gezongen"],
            "springen": ["sprong", "sprongen", "gesprongen"],
            "sluiten": ["sloot", "gesloten"],
            "kiezen": ["koos", "kozen", "gekozen"],
            "verliezen": ["verloor", "verloren"],
            "vergeten": ["vergat", "vergaten"],
            "begrijpen": ["begreep", "begrepen"],
            "trekken": ["trok", "trokken", "getrokken"],
            "dragen": ["droeg", "droegen", "gedragen"],
            "sterven": ["stierf", "stierven", "gestorven"],
            "bieden": ["bood", "boden", "geboden"],
            "schieten": ["schoot", "schoten", "geschoten"],
            "snijden": ["sneed", "sneden", "gesneden"],
            "stijgen": ["steeg", "stegen", "gestegen"],
            "breken": ["brak", "braken", "gebroken"],
            "bewegen": ["bewoog", "bewogen"],
            "zwemmen": ["zwom", "zwommen", "gezwommen"],
            "winnen": ["won", "wonnen", "gewonnen"],
            "klimmen": ["klom", "klommen", "geklommen"],
            "verdwijnen": ["verdween", "verdwenen"],
            "verschijnen": ["verscheen", "verschenen"],
            "schijnen": ["scheen", "schenen", "geschenen"],
            "vertrekken": ["vertrok", "vertrokken"],
            "genieten": ["genoot", "genoten"],
        ]
        var map: [String: String] = [:]
        for (infinitive, forms) in table {
            map[infinitive] = infinitive
            for form in forms { map[form] = infinitive }
        }
        return map
    }()
}
