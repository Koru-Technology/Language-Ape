import Foundation
import Testing
@testable import LanguageApe

private final class FixtureBundleToken {}

/// Lemma accuracy of the bundled lexicon against the gold lemmas of the UD Dutch-Alpino test split
/// (CC BY-SA 4.0, see Fixtures/UD_Dutch-Alpino/README.md). A data refresh that makes lemmas worse
/// fails here.
///
/// Scoring notes:
/// - UD joins compound parts and particle verbs with "_" and drops linking elements
///   ("levensstijl" → `leven_stijl`), so a prediction matches if it equals the parts joined with
///   any of the linkers ∅, -s-, -e-, -en-, -n-.
/// - A verb whose particle is split off elsewhere in the sentence ("brengen" in "... brengen ...
///   door") has the particle verb as gold lemma. Context-free lookup can't know that, so those
///   tokens are counted separately (the separable-verb detector handles them).
struct LemmaAccuracyTests {
    /// Measured on 2 December 2026 (60,678-lemma lexicon): 0.920 context-free on test content words
    /// (0.896 dev, 0.909 train); frequency-only ranking gives 0.884. The floor sits a little under the
    /// measured value so real regressions fail without flakiness.
    nonisolated static let contentWordFloor = 0.91

    struct GoldToken {
        var form: String
        var lemma: String
        var upos: String
    }

    static func loadSentences() throws -> [[GoldToken]] {
        let bundle = Bundle(for: FixtureBundleToken.self)
        let url = bundle.url(forResource: "nl_alpino-ud-test", withExtension: "conllu")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appending(path: "Fixtures/UD_Dutch-Alpino/nl_alpino-ud-test.conllu")
        return try loadSentences(from: url)
    }

    static func loadSentences(from url: URL) throws -> [[GoldToken]] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            try Test.cancel("UD Dutch-Alpino data isn't available at \(url.lastPathComponent).")
        }
        var sentences: [[GoldToken]] = []
        var current: [GoldToken] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.isEmpty {
                if !current.isEmpty { sentences.append(current) }
                current = []
                continue
            }
            guard !line.hasPrefix("#") else { continue }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 10 else { continue }
            let id = fields[0]
            guard !id.contains("-"), !id.contains(".") else { continue }   // multiword / empty nodes
            current.append(GoldToken(form: String(fields[1]), lemma: String(fields[2]), upos: String(fields[3])))
        }
        if !current.isEmpty { sentences.append(current) }
        return sentences
    }

    /// The gold lemma joined back into one word, with each possible linking element.
    static func goldVariants(_ lemma: String) -> Set<String> {
        let parts = lemma.lowercased().precomposedStringWithCanonicalMapping.split(separator: "_").map(String.init)
        guard parts.count > 1 else { return [parts.first ?? ""] }
        guard parts.count <= 4 else { return [parts.joined()] }
        var results: Set<String> = [parts[0]]
        for part in parts.dropFirst() {
            var next = Set<String>()
            for prefix in results {
                for linker in ["", "s", "e", "en", "n"] { next.insert(prefix + linker + part) }
            }
            results = next
        }
        return results
    }

    struct Score {
        var correct = 0
        var total = 0
        var accuracy: Double { total == 0 ? 0 : Double(correct) / Double(total) }
        mutating func add(_ hit: Bool) {
            total += 1
            if hit { correct += 1 }
        }
    }

    struct Report {
        var contextFree = Score(), withCues = Score(), allWords = Score(), proper = Score()
        var byPOS: [String: Score] = [:]
        var splitParticleVerbs = 0
        var misses: [String: Int] = [:]

        func summary(_ title: String) -> String {
            func percent(_ score: Score) -> String {
                String(format: "%.3f (%d/%d)", score.accuracy, score.correct, score.total)
            }
            return """
                \(title)
                  content words, context-free: \(percent(contextFree))
                  content words, with cues:    \(percent(withCues))
                  all words (no punctuation):  \(percent(allWords))
                  proper nouns:                \(percent(proper))
                  by POS: \(byPOS.sorted { $0.key < $1.key }.map { "\($0.key) \(String(format: "%.3f", $0.value.accuracy))" }.joined(separator: ", "))
                  split particle verbs skipped: \(splitParticleVerbs)
                """
        }

        func topMisses(_ count: Int) -> String {
            misses.sorted { $0.value > $1.value }.prefix(count).map { "    \($0.value)× \($0.key)" }
                .joined(separator: "\n")
        }
    }

    static func evaluate(_ sentences: [[GoldToken]], lexicon: any Lexicon, priors: Bool = true) -> Report {
        let content: Set<String> = ["NOUN", "VERB", "ADJ", "ADV"]
        var report = Report()
        for sentence in sentences {
            var previous: String?
            for token in sentence {
                defer { previous = token.upos == "PUNCT" ? nil : token.form.lowercased() }
                guard token.upos != "PUNCT", token.upos != "SYM" else { continue }
                let gold = goldVariants(token.lemma)
                let form = token.form.lowercased()
                // A particle verb whose particle stands elsewhere: not answerable without context.
                if token.upos == "VERB", token.lemma.contains("_"),
                   let particle = token.lemma.split(separator: "_").first, !form.hasPrefix(particle.lowercased()) {
                    report.splitParticleVerbs += 1
                    continue
                }
                let plain = Lemmatizer.lemmaCandidates(of: token.form, priors: priors, lexicon: lexicon).first ?? form
                let cued = Lemmatizer.lemmaCandidates(of: token.form, cue: Lemmatizer.cue(after: previous),
                                                      priors: priors, lexicon: lexicon).first ?? form
                report.allWords.add(gold.contains(plain))
                if token.upos == "PROPN" { report.proper.add(gold.contains(plain)) }
                guard content.contains(token.upos) else { continue }
                report.contextFree.add(gold.contains(plain))
                report.withCues.add(gold.contains(cued))
                report.byPOS[token.upos, default: Score()].add(gold.contains(plain))
                if !gold.contains(plain) {
                    report.misses["\(token.upos) \(form)→\(plain) (gold \(token.lemma))", default: 0] += 1
                }
            }
        }
        return report
    }

    @Test func lemmaAccuracyOnUDDutchAlpino() throws {
        guard let lexicon = SQLiteLexicon.bundled() else {
            try Test.cancel("lexicon.sqlite isn't in the app bundle.")
        }
        let sentences = try Self.loadSentences()
        let report = Self.evaluate(sentences, lexicon: lexicon)
        let frequencyOnly = Self.evaluate(sentences, lexicon: lexicon, priors: false)
        print(report.summary("UD Dutch-Alpino TEST lemma accuracy (with ranking priors)"))
        print(frequencyOnly.summary("UD Dutch-Alpino TEST lemma accuracy (frequency only)"))
        print("  most frequent misses:\n" + report.topMisses(30))
        #expect(report.contextFree.total > 3_000)
        #expect(report.contextFree.accuracy >= Self.contentWordFloor,
                "Content-word lemma accuracy \(report.contextFree.accuracy) fell below \(Self.contentWordFloor)")
        #expect(report.withCues.accuracy >= report.contextFree.accuracy - 0.005, "Context cues made lemmas worse")
    }

    /// Tuning aid: the dev and train splits, when the raw UD files are in build/lexicon-inputs
    /// (they are not committed). Skipped elsewhere.
    @Test func lemmaAccuracyOnDevAndTrainSplits() throws {
        guard let lexicon = SQLiteLexicon.bundled() else {
            try Test.cancel("lexicon.sqlite isn't in the app bundle.")
        }
        let inputs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "build/lexicon-inputs")
        for split in ["dev", "train"] {
            let sentences = try Self.loadSentences(from: inputs.appending(path: "ud_alpino_\(split).conllu"))
            print(Self.evaluate(sentences, lexicon: lexicon).summary("UD \(split.uppercased()) (with ranking priors)"))
            print(Self.evaluate(sentences, lexicon: lexicon, priors: false).summary("UD \(split.uppercased()) (frequency only)"))
            if split == "dev" { print("  most frequent misses:\n" + Self.evaluate(sentences, lexicon: lexicon).topMisses(40)) }
        }
    }

    @Test func goldVariantsRestoreLinkers() {
        #expect(Self.goldVariants("leven_stijl").contains("levensstijl"))
        #expect(Self.goldVariants("boek_kast").contains("boekenkast"))
        #expect(Self.goldVariants("op_bellen").contains("opbellen"))
        #expect(Self.goldVariants("Huis") == ["huis"])
    }
}
