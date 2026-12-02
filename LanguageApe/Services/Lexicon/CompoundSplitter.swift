import Foundation

/// A compound split into known parts: "gemeentebelastingaanslag" → gemeente + belasting + aanslag.
nonisolated struct CompoundSplit: Sendable, Hashable {
    /// The parts as they appear in the word, without linking elements ("gemeente", "belasting", "aanslag").
    var parts: [String]
    /// The linking element after each part except the last ("", "s", "e", "en"); count == parts.count - 1.
    var linkers: [String]
    /// The lexicon entry for each part, when found.
    var partEntries: [LexiconEntry?]

    /// The head (last part) decides the compound's article and word class.
    var head: LexiconEntry? { partEntries.last ?? nil }
}

/// Splits Dutch compounds the lexicon doesn't list.
///
/// Dictionary-plus-frequency design (the best-performing approach on the van Zaanen et al. Dutch
/// compound benchmark, F1 0.917 for the dictionary-based NL Splitter), adapted from Koehn & Knight
/// (2003):
/// - **Lexicon-first**: a word the lexicon knows is never split (blocks "verkeer" → ver+keer,
///   "bedrag" → bed+rag).
/// - Segmentations are enumerated by dynamic programming over parts of at least
///   `minimumPartLength` letters that the lexicon knows as content words, joined by the linking
///   elements ∅, -s-, -e- or -en- ("aanwezigheid·s·lijst", "boek·en·kast").
/// - The last part (the head) must be a known noun, verb or adjective form; it gives the compound
///   its article.
/// - The segmentation with the fewest parts wins, so known sub-compounds stay whole ("luchtvaart"
///   in "luchtvaartautoriteiten"); among equals, the geometric mean of the parts' corpus
///   frequencies (the arithmetic mean of their Zipf values) decides, as in Koehn & Knight. A split
///   must beat `minimumScore`.
nonisolated enum CompoundSplitter {
    static let minimumPartLength = 3
    static let linkers = ["", "s", "e", "en"]
    /// Mean Zipf value a split needs. Rare parts (Zipf < ~1.5) make false splits likely.
    static let minimumScore = 1.5
    /// Every part must be at least this common (Zipf); three-letter parts must be clearly common.
    static let minimumPartZipf = 1.0
    static let minimumShortPartZipf = 2.5
    /// Words longer than this aren't split (keeps the search bounded).
    static let maximumWordLength = 60

    /// - Parameter splitKnownWords: also split words the lexicon lists (for showing the parts of a
    ///   known compound, and for evaluation). Off by default: lexicon-first.
    static func split(_ word: String, lexicon: any Lexicon, splitKnownWords: Bool = false) -> CompoundSplit? {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters.subtracting(["-"])))
        guard trimmed.count >= minimumPartLength * 2, trimmed.count <= maximumWordLength,
              trimmed.allSatisfy({ $0.isLetter || $0 == "-" }) else { return nil }
        // (`analyses` rather than `Lexicon.contains`, which is main-actor isolated.)
        if !splitKnownWords, !lexicon.analyses(of: trimmed).isEmpty { return nil }

        if trimmed.contains("-") { return hyphenated(trimmed, lexicon: lexicon) }

        var search = Search(word: Array(trimmed), lexicon: lexicon)
        guard let best = search.best(from: 0, requireSplit: true), best.parts.count >= 2,
              best.score >= minimumScore,
              !endsInDerivationalSuffix(trimmed, head: best.parts[best.parts.count - 1].text) else { return nil }
        return CompoundSplit(parts: best.parts.map(\.text), linkers: best.parts.dropLast().map(\.linker),
                             partEntries: best.parts.map(\.entry))
    }

    /// "uniformering" → uniforme+ring, "martelaarschap" → martelaars+chap: the word ends in a
    /// derivational suffix that the "head" only covers part of, so it isn't a compound.
    static func endsInDerivationalSuffix(_ word: String, head: String) -> Bool {
        let word = word.lowercased()
        return ["ering", "heid", "schap", "isme", "nis"].contains { suffix in
            word.hasSuffix(suffix) && head.count < suffix.count + 2
        }
    }

    /// "e-mailadres", "Noord-Holland": split at hyphens when every piece is known or is itself a
    /// splittable compound (whose parts are then listed in place).
    private static func hyphenated(_ word: String, lexicon: any Lexicon) -> CompoundSplit? {
        let pieces = word.split(separator: "-").map(String.init)
        guard pieces.count >= 2 else { return nil }
        var result = CompoundSplit(parts: [], linkers: [], partEntries: [])
        for (index, piece) in pieces.enumerated() {
            if index > 0 { result.linkers.append("") }
            if let entry = lexicon.analyses(of: piece).first?.entry {
                result.parts.append(piece)
                result.partEntries.append(entry)
            } else if let inner = split(piece, lexicon: lexicon) {
                result.parts += inner.parts
                result.linkers += inner.linkers
                result.partEntries += inner.partEntries
            } else {
                return nil
            }
        }
        return result
    }

    // MARK: - Search

    private struct Part {
        var text: String
        var linker: String
        var entry: LexiconEntry
        var zipf: Double
    }

    private struct Candidate {
        var parts: [Part]
        var score: Double { parts.map(\.zipf).reduce(0, +) / Double(max(parts.count, 1)) }
    }

    private struct Search {
        let word: [Character]
        let lexicon: any Lexicon
        var memo: [Int: Candidate?] = [:]
        var lookups: [String: (entry: LexiconEntry, zipf: Double)?] = [:]

        init(word: [Character], lexicon: any Lexicon) {
            self.word = word
            self.lexicon = lexicon
        }

        /// The best segmentation of `word[start...]` into one or more parts whose last part is a head.
        mutating func best(from start: Int, requireSplit: Bool = false) -> Candidate? {
            if !requireSplit, let cached = memo[start] { return cached }
            var winner: Candidate?
            let n = word.count
            // The rest of the word as a single (head) part.
            if !requireSplit, n - start >= CompoundSplitter.minimumPartLength,
               let head = known(start, n, asHead: true) {
                winner = Candidate(parts: [Part(text: String(word[start..<n]), linker: "", entry: head.entry, zipf: head.zipf)])
            }
            // A non-head part, a linker, then the best split of the remainder.
            var end = start + CompoundSplitter.minimumPartLength
            while end <= n - CompoundSplitter.minimumPartLength {
                if let part = known(start, end, asHead: false) {
                    for linker in CompoundSplitter.linkers {
                        let next = end + linker.count
                        guard next <= n - CompoundSplitter.minimumPartLength,
                              String(word[end..<next]) == linker,
                              let rest = best(from: next) else { continue }
                        let candidate = Candidate(parts: [Part(text: String(word[start..<end]), linker: linker,
                                                               entry: part.entry, zipf: part.zipf)] + rest.parts)
                        guard !Self.isDerivationalSuffix(linker + rest.parts[0].text.lowercased()) else { continue }
                        if Self.isBetter(candidate, than: winner) { winner = candidate }
                    }
                }
                end += 1
            }
            if !requireSplit { memo[start] = winner }
            return winner
        }

        /// "uniform·e·ring", "protocol·lering", "martelaar·schap": the "head" is really a derivational
        /// suffix (-ering, -heid, -schap, -isme, -nis), so the word isn't a compound.
        static func isDerivationalSuffix(_ tail: String) -> Bool {
            let suffixes = ["ering", "heid", "schap", "isme", "nis"]
            if suffixes.contains(tail) { return true }
            return tail.count == 6 && tail.hasSuffix("ering")   // "lering", "tering"
        }

        /// Fewest parts first (the longest known parts: "luchtvaart+autoriteiten", not
        /// "lucht+vaart+autoriteiten"), then the higher mean frequency.
        static func isBetter(_ a: Candidate, than b: Candidate?) -> Bool {
            guard let b else { return true }
            if a.parts.count != b.parts.count { return a.parts.count < b.parts.count }
            return a.score > b.score + 0.000_1
        }

        /// The most frequent content-word entry for `word[start..<end]`, if the lexicon knows it.
        mutating func known(_ start: Int, _ end: Int, asHead: Bool) -> (entry: LexiconEntry, zipf: Double)? {
            let text = String(word[start..<end]).lowercased()
            let key = (asHead ? "h:" : "m:") + text
            if let cached = lookups[key] { return cached }
            let allowed: Set<PartOfSpeech> = asHead ? [.noun, .verb, .adj] : [.noun, .verb, .adj, .num, .adv, .prep]
            // Short parts cause most false splits ("tet+anus"), so they must be common words.
            let minimumZipf = text.count <= 3 ? CompoundSplitter.minimumShortPartZipf : CompoundSplitter.minimumPartZipf
            let found = lexicon.analyses(of: text)
                .filter { allowed.contains($0.entry.pos) && $0.entry.frequency >= minimumZipf }
                .max { $0.entry.frequency < $1.entry.frequency }
                .map { (entry: $0.entry, zipf: $0.entry.frequency) }
            lookups[key] = found
            return found
        }
    }
}
