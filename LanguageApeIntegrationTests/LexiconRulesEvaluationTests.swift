import Foundation
import Testing
@testable import LanguageApe

/// Measures `SeparableVerbDetector` and `CompoundSplitter` on the bundled lexicon against the
/// UD Dutch-Alpino test split (gold `compound:prt` relations and underscore compound lemmas).
/// Prints precision and recall, and fails if they drop below the floors, which sit a little
/// under the values measured when the rules were written (see each test).
@Suite(.serialized)
struct LexiconRulesEvaluationTests {
    // MARK: - Data

    /// One UD token.
    struct UDToken {
        var id: Int
        var form: String
        var lemma: String
        var upos: String
        var head: Int
        var deprel: String
    }

    struct UDSentence {
        var text: String
        var tokens: [UDToken]
    }

    static var fixtureURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/UD_Dutch-Alpino/nl_alpino-ud-test.conllu")
    }

    /// The git-ignored raw UD files (train/dev) used for tuning; absent in CI and on devices.
    static var tuningInputsURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "build/lexicon-inputs")
    }

    static func loadSentences() throws -> [UDSentence] {
        try loadSentences(from: fixtureURL)
    }

    static func loadSentences(from url: URL) throws -> [UDSentence] {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            try Test.cancel("UD Dutch-Alpino data not found at \(url.path).")
        }
        var sentences: [UDSentence] = []
        var text = ""
        var tokens: [UDToken] = []
        for line in content.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("# text = ") {
                text = String(line.dropFirst("# text = ".count))
            } else if line.isEmpty {
                if !tokens.isEmpty { sentences.append(UDSentence(text: text, tokens: tokens)) }
                tokens = []
                text = ""
            } else if !line.hasPrefix("#") {
                let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard columns.count >= 8, let id = Int(columns[0]) else { continue }   // skip ranges and empty nodes
                tokens.append(UDToken(id: id, form: columns[1], lemma: columns[2], upos: columns[3],
                                      head: Int(columns[6]) ?? 0, deprel: columns[7]))
            }
        }
        if !tokens.isEmpty { sentences.append(UDSentence(text: text, tokens: tokens)) }
        return sentences
    }

    static func lexicon() throws -> SQLiteLexicon {
        guard let lexicon = SQLiteLexicon.bundled() else {
            try Test.cancel("The bundled lexicon.sqlite isn't in the test host.")
        }
        return lexicon
    }

    /// Maps UD token ids to `ReaderPage` word-token indices by finding each form in the text in order.
    static func align(_ sentence: UDSentence, to page: ReaderPage) -> [Int: Int] {
        var startToIndex: [String.Index: Int] = [:]
        for (index, token) in page.tokens.enumerated() where token.isWord {
            startToIndex[token.range.lowerBound] = index
        }
        var mapping: [Int: Int] = [:]
        var cursor = page.text.startIndex
        for token in sentence.tokens {
            guard let found = page.text.range(of: token.form, range: cursor..<page.text.endIndex) else { continue }
            if let index = startToIndex[found.lowerBound], page.tokens[index].text == token.form {
                mapping[token.id] = index
            }
            cursor = found.upperBound
        }
        return mapping
    }

    struct Score: CustomStringConvertible {
        var truePositives = 0
        var predicted = 0
        var gold = 0
        var precision: Double { predicted == 0 ? 0 : Double(truePositives) / Double(predicted) }
        var recall: Double { gold == 0 ? 0 : Double(truePositives) / Double(gold) }
        var f1: Double { precision + recall == 0 ? 0 : 2 * precision * recall / (precision + recall) }
        var description: String {
            String(format: "P %.3f R %.3f F1 %.3f (tp %d, predicted %d, gold %d)",
                   precision, recall, f1, truePositives, predicted, gold)
        }
    }

    // MARK: - Separable verbs

    struct Pair: Hashable {
        var verb: Int
        var particle: Int
    }

    /// The result of running the detector over UD sentences.
    struct SeparableEvaluation {
        var split = Score()
        var joined = Score()
        /// Split pairs and joined forms the detector marks `.high` (auto-applied) vs `.suggestion`.
        var high = Score()
        var suggestion = Score()
        var lemmaAgreement = (correct: 0, total: 0)
        /// False positives grouped by "kind particle" ("split toe", "joined", "te-inf uit"), with examples.
        var falsePositives: [String: [String]] = [:]
        var missed: [String] = []
        var missedJoined: [String] = []
    }

    /// Split separable verbs ("belt … op", "op te bellen"): a predicted (verb, particle) token pair is
    /// correct when UD links that particle to that verb with `compound:prt`.
    /// Joined forms ("opgebeld", "meedoen"): a predicted token is correct when its UD lemma joins
    /// particle and verb with "_" and no particle is split off.
    static func evaluateSeparable(_ sentences: [UDSentence], lexicon: any Lexicon) -> SeparableEvaluation {
        var result = SeparableEvaluation()
        for sentence in sentences {
            let page = ReaderPage(paragraphs: [sentence.text], lexicon: lexicon)
            let map = Self.align(sentence, to: page)
            let byID = Dictionary(uniqueKeysWithValues: sentence.tokens.map { ($0.id, $0) })

            // Gold.
            var goldPairs = Set<Pair>()
            var headsWithParticle = Set<Int>()
            for token in sentence.tokens where token.deprel == "compound:prt" {
                headsWithParticle.insert(token.head)
                if let verb = map[token.head], let particle = map[token.id] {
                    goldPairs.insert(Pair(verb: verb, particle: particle))
                }
            }
            var goldJoined = Set<Int>()
            for token in sentence.tokens
            where ["VERB", "AUX"].contains(token.upos) && token.lemma.contains("_")
                && !headsWithParticle.contains(token.id) && !token.form.contains(" ") {
                if let index = map[token.id] { goldJoined.insert(index) }
            }

            // Predictions: tap every word. A pair predicted with both confidences counts as a suggestion.
            var predictedPairs: [Pair: SeparableVerbMatch.Confidence] = [:]
            var predictedJoined: [Int: SeparableVerbMatch.Confidence] = [:]
            var predictedLemma: [Int: String] = [:]
            for index in page.wordIndices {
                guard let match = SeparableVerbDetector.match(for: index, in: page, lexicon: lexicon) else { continue }
                if let particle = match.particleTokenIndex {
                    let pair = Pair(verb: match.verbTokenIndex, particle: particle)
                    predictedPairs[pair] = predictedPairs[pair] == .suggestion ? .suggestion : match.confidence
                } else {
                    let verb = match.verbTokenIndex
                    predictedJoined[verb] = predictedJoined[verb] == .suggestion ? .suggestion : match.confidence
                }
                predictedLemma[match.verbTokenIndex] = match.entry.lemma.lowercased()
            }

            func show(_ pair: Pair) -> String { "\(page.tokens[pair.verb].text)…\(page.tokens[pair.particle].text)" }
            func kind(_ pair: Pair) -> String {
                if pair.particle < pair.verb {
                    let between = page.wordIndices.filter { $0 > pair.particle && $0 < pair.verb }
                    return between.count == 1 && page.tokens[between[0]].text.lowercased() == "te" ? "te-inf" : "cluster"
                }
                return "split"
            }
            for (pair, confidence) in predictedPairs where !goldPairs.contains(pair) {
                let key = "\(kind(pair)) \(page.tokens[pair.particle].text.lowercased()) [\(confidence)]"
                result.falsePositives[key, default: []].append("\(show(pair)) → \(predictedLemma[pair.verb] ?? "?") | \(sentence.text)")
            }
            for (index, confidence) in predictedJoined where !goldJoined.contains(index) {
                result.falsePositives["joined [\(confidence)]", default: []]
                    .append("\(page.tokens[index].text) → \(predictedLemma[index] ?? "?") | \(sentence.text)")
            }
            for pair in goldPairs.subtracting(predictedPairs.keys) {
                result.missed.append("\(show(pair)) | \(sentence.text)")
            }
            for index in goldJoined.subtracting(predictedJoined.keys) {
                result.missedJoined.append("\(page.tokens[index].text) | \(sentence.text)")
            }
            let pairKeys = Set(predictedPairs.keys)
            let joinedKeys = Set(predictedJoined.keys)
            result.split.truePositives += pairKeys.intersection(goldPairs).count
            result.split.predicted += pairKeys.count
            result.split.gold += goldPairs.count
            result.joined.truePositives += joinedKeys.intersection(goldJoined).count
            result.joined.predicted += joinedKeys.count
            result.joined.gold += goldJoined.count
            for (pair, confidence) in predictedPairs {
                let correct = goldPairs.contains(pair)
                if confidence == .high { result.high.predicted += 1; if correct { result.high.truePositives += 1 } }
                else { result.suggestion.predicted += 1; if correct { result.suggestion.truePositives += 1 } }
            }
            for (index, confidence) in predictedJoined {
                let correct = goldJoined.contains(index)
                if confidence == .high { result.high.predicted += 1; if correct { result.high.truePositives += 1 } }
                else { result.suggestion.predicted += 1; if correct { result.suggestion.truePositives += 1 } }
            }

            // Does the suggested verb match UD's lemma ("op_bellen" → "opbellen")?
            let reverse = Dictionary(map.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
            for pair in pairKeys.intersection(goldPairs) {
                if let udID = reverse[pair.verb], let gold = byID[udID] {
                    result.lemmaAgreement.total += 1
                    if gold.lemma.replacingOccurrences(of: "_", with: "").lowercased() == predictedLemma[pair.verb] {
                        result.lemmaAgreement.correct += 1
                    }
                }
            }
        }
        return result
    }

    static func report(_ evaluation: SeparableEvaluation, label: String, missedLimit: Int, falseLimit: Int) {
        for (key, lines) in evaluation.falsePositives.sorted(by: { $0.value.count > $1.value.count }) {
            print("FP \(label) \(key): \(lines.count)")
            for line in lines.prefix(falseLimit) { print("   \(line)") }
        }
        for line in evaluation.missed.prefix(missedLimit) { print("SPLIT-MISSED \(label) \(line)") }
        for line in evaluation.missedJoined.prefix(missedLimit) { print("JOINED-MISSED \(label) \(line)") }
        print("Separable verbs, split (\(label)): \(evaluation.split)")
        print("Separable verbs, joined (\(label)): \(evaluation.joined)")
        print("Separable verbs, high confidence (\(label)): P \(String(format: "%.3f", evaluation.high.precision)) (\(evaluation.high.truePositives)/\(evaluation.high.predicted))")
        print("Separable verbs, suggestion only (\(label)): P \(String(format: "%.3f", evaluation.suggestion.precision)) (\(evaluation.suggestion.truePositives)/\(evaluation.suggestion.predicted))")
        print("Separable verbs, lemma agreement on correct split pairs (\(label)): \(evaluation.lemmaAgreement.correct)/\(evaluation.lemmaAgreement.total)")
    }

    /// The held-out gate: the committed UD Dutch-Alpino test split. Don't tune rules on it.
    @Test func separableVerbsAgainstUD() throws {
        let lexicon = try Self.lexicon()
        let evaluation = Self.evaluateSeparable(try Self.loadSentences(), lexicon: lexicon)
        Self.report(evaluation, label: "UD Dutch-Alpino test", missedLimit: 40, falseLimit: 25)
        let split = evaluation.split, joined = evaluation.joined

        #expect(split.gold > 50, "Too few gold particle verbs; is the fixture right?")
        #expect(split.precision >= Self.floors.splitPrecision, "\(split)")
        #expect(split.recall >= Self.floors.splitRecall, "\(split)")
        #expect(joined.precision >= Self.floors.joinedPrecision, "\(joined)")
        #expect(joined.recall >= Self.floors.joinedRecall, "\(joined)")
        #expect(evaluation.high.precision >= Self.floors.highPrecision, "high confidence: \(evaluation.high)")
    }

    /// Tuning aid: the train and dev splits (about 10x the test split), when the raw UD files are in
    /// build/lexicon-inputs. Prints every false positive grouped by pattern. Skipped elsewhere.
    @Test func separableVerbsOnTrainAndDev() throws {
        let lexicon = try Self.lexicon()
        let train = try Self.loadSentences(from: Self.tuningInputsURL.appending(path: "ud_alpino_train.conllu"))
        let dev = try Self.loadSentences(from: Self.tuningInputsURL.appending(path: "ud_alpino_dev.conllu"))
        let evaluation = Self.evaluateSeparable(train + dev, lexicon: lexicon)
        Self.report(evaluation, label: "UD Dutch-Alpino train+dev", missedLimit: 0, falseLimit: 1_000)
        #expect(evaluation.high.precision >= Self.floors.highPrecision, "high confidence: \(evaluation.high)")
    }

    // MARK: - Idioms on the real lexicon

    /// The two false positives found in the first evaluation, plus idioms the reader should find.
    @Test func knownIdiomCases() throws {
        let lexicon = try Self.lexicon()
        func page(_ text: String) -> ReaderPage { ReaderPage(paragraphs: [text], lexicon: lexicon) }
        func index(_ word: String, in page: ReaderPage) throws -> Int {
            try #require(page.wordIndices.first { page.tokens[$0].text == word }, "\(word) not on page")
        }

        // "liet … te wensen over" is te wensen overlaten, not toewensen.
        let wensen = page("De communicatie over te nemen maatregelen liet tot nu toe te wensen over, erkent Huisinga.")
        for word in ["toe", "wensen"] {
            let match = SeparableVerbDetector.match(for: try index(word, in: wensen), in: wensen, lexicon: lexicon)
            #expect(match?.entry.lemma.lowercased() != "toewensen", "\(word): \(String(describing: match?.entry.lemma))")
        }
        #expect(IdiomDetector.match(for: try index("wensen", in: wensen), in: wensen, lexicon: lexicon)?.idiom.phrase
                == "te wensen overlaten")

        // "munt uit te slaan" is munt slaan uit, not uitslaan.
        let munt = page("Hij wil in eigen land politieke munt uit te slaan.")
        for word in ["uit", "slaan"] {
            let match = SeparableVerbDetector.match(for: try index(word, in: munt), in: munt, lexicon: lexicon)
            #expect(match?.entry.lemma.lowercased() != "uitslaan", "\(word): \(String(describing: match?.entry.lemma))")
        }
        #expect(IdiomDetector.match(for: try index("munt", in: munt), in: munt, lexicon: lexicon)?.idiom.phrase
                == "munt slaan uit")

        // The verb moved away from "te maken".
        let maken = page("Zijn dood heeft mogelijk te maken met bedreigingen aan zijn adres.")
        let idiom = IdiomDetector.match(for: try index("maken", in: maken), in: maken, lexicon: lexicon)
        #expect(idiom?.idiom.phrase.hasPrefix("te maken hebben") == true, "\(String(describing: idiom?.idiom.phrase))")

        // Genuine separable verbs still work, and confidently.
        let bellen = page("Ik bel haar morgen op.")
        let bel = SeparableVerbDetector.match(for: try index("bel", in: bellen), in: bellen, lexicon: lexicon)
        #expect(bel?.entry.lemma == "opbellen")
        #expect(bel?.confidence == .high)
        let uitzien = page("Je ziet er goed uit.")
        let ziet = SeparableVerbDetector.match(for: try index("ziet", in: uitzien), in: uitzien, lexicon: lexicon)
        #expect(ziet?.entry.lemma == "uitzien")
        #expect(ziet?.confidence == .suggestion)
    }

    /// Idioms found on the test split, printed for eyeballing (no gold standard exists for them).
    @Test func idiomMatchesOnUD() throws {
        let lexicon = try Self.lexicon()
        var found: [String] = []
        for sentence in try Self.loadSentences() {
            let page = ReaderPage(paragraphs: [sentence.text], lexicon: lexicon)
            var seen = Set<[Int]>()
            for index in page.wordIndices {
                guard let match = IdiomDetector.match(for: index, in: page, lexicon: lexicon),
                      seen.insert(match.tokenIndices).inserted else { continue }
                let words = match.tokenIndices.map { page.tokens[$0].text }.joined(separator: " ")
                found.append("\(match.idiom.phrase) [\(words)] | \(sentence.text)")
            }
        }
        for line in found { print("IDIOM \(line)") }
        print("Idioms found on UD Dutch-Alpino test: \(found.count)")
        #expect(found.count > 10)
    }

    // MARK: - Compounds

    /// Nouns whose UD lemma marks compound boundaries ("grond_wet") are gold compounds. A predicted
    /// split counts as correct when the word is a gold compound with the same number of parts.
    /// Measured twice: as shipped (lexicon-first, so listed compounds are never split) and with
    /// `splitKnownWords` (segmentation quality on every noun).
    @Test func compoundsAgainstUD() throws {
        let lexicon = try Self.lexicon()
        var shipped = Score()
        var all = Score()
        var falseSplitsOfSimpleNouns = (split: 0, total: 0)
        var seen = Set<String>()

        for sentence in try Self.loadSentences() {
            for token in sentence.tokens where token.upos == "NOUN" {
                let form = token.form
                guard form.count >= 6, form.allSatisfy(\.isLetter), seen.insert(form.lowercased()).inserted else { continue }
                let goldParts = token.lemma.split(separator: "_").count
                let isCompound = goldParts >= 2

                let asShipped = CompoundSplitter.split(form, lexicon: lexicon)
                let everyNoun = CompoundSplitter.split(form, lexicon: lexicon, splitKnownWords: true)

                if isCompound { shipped.gold += 1; all.gold += 1 }
                if let asShipped, !isCompound || asShipped.parts.count != goldParts,
                   Self.errorSamples.compoundFalse.count < 40 {
                    Self.errorSamples.compoundFalse.append("\(form) → \(asShipped.parts.joined(separator: "+")) (gold \(token.lemma))")
                }
                if asShipped == nil, isCompound, Self.errorSamples.compoundMissed.count < 30 {
                    let known = !lexicon.analyses(of: form).isEmpty
                    Self.errorSamples.compoundMissed.append("\(form) (gold \(token.lemma))\(known ? " [in lexicon]" : "")")
                }
                if let asShipped {
                    shipped.predicted += 1
                    if isCompound, asShipped.parts.count == goldParts { shipped.truePositives += 1 }
                }
                if let everyNoun {
                    all.predicted += 1
                    if isCompound, everyNoun.parts.count == goldParts { all.truePositives += 1 }
                }
                if !isCompound {
                    falseSplitsOfSimpleNouns.total += 1
                    if asShipped != nil { falseSplitsOfSimpleNouns.split += 1 }
                }
            }
        }

        for line in Self.errorSamples.compoundFalse { print("COMPOUND-FALSE \(line)") }
        for line in Self.errorSamples.compoundMissed { print("COMPOUND-MISSED \(line)") }
        print("Compounds as shipped (lexicon-first, distinct nouns ≥ 6 letters): \(shipped)")
        print("Compounds, splitting known words too: \(all)")
        print("Simple nouns split by mistake (as shipped): \(falseSplitsOfSimpleNouns.split)/\(falseSplitsOfSimpleNouns.total)")

        #expect(shipped.gold > 100, "Too few gold compounds; is the fixture right?")
        #expect(shipped.precision >= Self.floors.compoundShippedPrecision, "\(shipped)")
        #expect(all.precision >= Self.floors.compoundAllPrecision, "\(all)")
        #expect(all.recall >= Self.floors.compoundAllRecall, "\(all)")
    }

    /// A few errors of each kind, printed with the scores to guide rule changes.
    nonisolated(unsafe) static var errorSamples = (compoundFalse: [String](), compoundMissed: [String]())

    // MARK: - Floors

    /// Set a little under the values measured on 2026-12-02 with the bundled lexicon (schema 2) on
    /// the UD Dutch-Alpino test split (the held-out gate; rules are tuned on train+dev only):
    /// - split separable verbs P 1.000 R 0.333 (UD's `compound:prt` also covers idioms such as
    ///   "te maken hebben" and "laten zien", which no lexicon lists, so recall stays low by design);
    /// - joined separable verbs P 1.000 R 0.629 (most misses are adjectival participles and verbs
    ///   missing from the lexicon, e.g. "meedraaien");
    /// - high-confidence (auto-applied) matches P 1.000; on train+dev 0.980 (2,252 of 2,298);
    /// - compounds as shipped P 0.902 (R 0.636: listed compounds aren't split);
    ///   with `splitKnownWords` P 0.542 R 0.915 (UD doesn't mark lexicalised compounds like "werkveld").
    /// Precision floors only ever go up. The recall floors were lowered (split 0.33 → 0.32, joined
    /// 0.63 → 0.60) when the detector traded recall for precision to apply matches automatically.
    static let floors = (
        splitPrecision: 0.95, splitRecall: 0.32,
        joinedPrecision: 0.97, joinedRecall: 0.60,
        highPrecision: 0.97,
        compoundShippedPrecision: 0.85, compoundAllPrecision: 0.50, compoundAllRecall: 0.85
    )
}
