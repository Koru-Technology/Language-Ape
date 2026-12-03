import CoreGraphics
import Foundation
import Synchronization

/// One page of a story, tokenized as a single string so that every token range
/// (and therefore every selection) indexes into the same `text`.
///
/// `text` is the page's paragraphs joined by `"\n\n"`. Token indices are global for the
/// page; `paragraphs` lists the indices that belong to each paragraph (separators excluded).
nonisolated struct ReaderPage: Sendable {
    static let paragraphSeparator = "\n\n"

    /// Identifies this tokenization, so word frames reported for an earlier page are never mixed in.
    let id = UUID()
    let text: String
    let tokens: [Token]
    let paragraphs: [[Int]]
    /// Where dictionary forms come from, for matching saved words in any form.
    let lexicon: any Lexicon

    init(paragraphs: [String], lexicon: any Lexicon = LexiconStore.shared) {
        self.lexicon = lexicon
        // Single newlines inside a paragraph read as spaces.
        let cleaned = paragraphs
            .map { $0.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        text = cleaned.joined(separator: Self.paragraphSeparator)
        tokens = Tokenizer.tokenize(text)

        var groups: [[Int]] = cleaned.isEmpty ? [] : [[]]
        for (index, token) in tokens.enumerated() {
            if !token.isWord, token.text.contains("\n") {
                groups.append([])
            } else {
                groups[groups.count - 1].append(index)
            }
        }
        self.paragraphs = groups.filter { !$0.isEmpty }
    }

    var wordIndices: [Int] { tokens.indices.filter { tokens[$0].isWord } }

    /// Where a token range sits in `text`.
    func sourceRange(_ range: ClosedRange<Int>) -> Range<String.Index> {
        tokens[range.lowerBound].range.lowerBound..<tokens[range.upperBound].range.upperBound
    }

    /// The original text covered by a token range, with paragraph breaks collapsed.
    func text(for range: ClosedRange<Int>) -> String {
        String(text[sourceRange(range)])
            .replacingOccurrences(of: Self.paragraphSeparator, with: " ")
    }

    /// The sentence(s) around a token range, used as context for saved words.
    func context(for range: ClosedRange<Int>) -> String {
        Tokenizer.sentence(containing: sourceRange(range), in: text)
            .replacingOccurrences(of: Self.paragraphSeparator, with: " ")
    }

    /// Candidate lemmas of the word tokens (nil for spaces and punctuation), preferred first,
    /// computed on first use and shared by copies of this page. See `Lemmatizer`.
    var lemmaCandidates: [[String]?] {
        lemmaCache.value.withLock { cached in
            if let cached { return cached }
            let candidates = Lemmatizer.lemmaCandidates(for: tokens, lexicon: lexicon)
            cached = candidates
            return candidates
        }
    }

    /// The preferred lemma of each word token (nil for spaces and punctuation).
    var matchKeys: [String?] { lemmaCandidates.map { $0?.first } }

    private let lemmaCache = LemmaCache()

    private final class LemmaCache: Sendable {
        let value = Mutex<[[String]?]?>(nil)
    }

    /// Token indices of saved words and phrases on this page, for highlighting:
    /// - every occurrence of the term's exact text that starts and ends on word boundaries
    ///   (so "el" doesn't match inside "hotel"), and
    /// - every word, or run of consecutive words within a paragraph, with the same dictionary
    ///   forms as the term (saving "lopen" also highlights "liep"; "molen" highlights "molens").
    func tokenIndices(matching terms: [SavedTerm]) -> Set<Int> {
        guard !terms.isEmpty else { return [] }
        var starts: [String.Index: Int] = [:]
        var ends: [String.Index: Int] = [:]
        var byWord: [String: [Int]] = [:]
        for (index, token) in tokens.enumerated() where token.isWord {
            starts[token.range.lowerBound] = index
            ends[token.range.upperBound] = index
            byWord[token.text.lowercased(), default: []].append(index)
        }
        var result = Set<Int>()
        for saved in terms {
            let term = saved.term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            // A single word is a whole token: look it up instead of scanning the page text
            // (a long page with hundreds of saved words stays fast).
            if term.allSatisfy({ $0.isLetter || $0.isNumber }) {
                result.formUnion(byWord[term.lowercased()] ?? [])
                continue
            }
            var searchStart = text.startIndex
            while searchStart < text.endIndex,
                  let match = text.range(of: term, options: [.caseInsensitive], range: searchStart..<text.endIndex) {
                if let first = starts[match.lowerBound], let last = ends[match.upperBound], first <= last {
                    result.formUnion(first...last)
                }
                searchStart = match.upperBound
            }
        }
        result.formUnion(lemmaMatches(terms))
        return result
    }

    private func lemmaMatches(_ terms: [SavedTerm]) -> Set<Int> {
        let candidates = lemmaCandidates
        // Word token indices by candidate lemma, and each word's position among the words.
        var single: [String: [Int]] = [:]
        var words: [Int] = []
        var position: [Int: Int] = [:]
        for (index, lemmas) in candidates.enumerated() {
            guard let lemmas else { continue }
            for lemma in Set(lemmas) { single[lemma, default: []].append(index) }
            position[index] = words.count
            words.append(index)
        }
        var result = Set<Int>()
        for saved in terms {
            let termKeys = Lemmatizer.matchKeys(for: saved, lexicon: lexicon)
            guard let firstKey = termKeys.first else { continue }
            if termKeys.count == 1 {
                result.formUnion(single[firstKey] ?? [])
                continue
            }
            // Phrases: consecutive words whose keys match in order, within one paragraph.
            for start in single[firstKey] ?? [] {
                guard let from = position[start], from + termKeys.count <= words.count else { continue }
                let run = words[from..<(from + termKeys.count)]
                let matches = zip(run, termKeys).allSatisfy { candidates[$0]?.contains($1) == true }
                guard matches, let last = run.last else { continue }
                let crossesParagraph = (start...last).contains { !tokens[$0].isWord && tokens[$0].text.contains("\n") }
                if !crossesParagraph { result.formUnion(start...last) }
            }
        }
        return result
    }
}

/// Tap and drag selection over the word tokens of a `ReaderPage`.
///
/// Pure logic: the view supplies points and a frame map (word token index → frame, in the
/// reader's coordinate space). A selection is always a token range that starts and ends on a word.
nonisolated struct SelectionModel: Sendable {
    /// How far (in points) from a word a tap may land and still select it.
    static let tapTolerance: CGFloat = 24

    let page: ReaderPage
    private(set) var selection: ClosedRange<Int>?
    private(set) var dragAnchor: Int?

    init(page: ReaderPage) {
        self.page = page
    }

    var isDragging: Bool { dragAnchor != nil }

    var selectedText: String? { selection.map(page.text(for:)) }
    var context: String? { selection.map(page.context(for:)) }

    /// Select the word under (or next to, on the same line) `point`.
    /// Returns false and clears the selection when the tap isn't on a word.
    @discardableResult
    mutating func tap(at point: CGPoint, frames: [Int: CGRect]) -> Bool {
        let frames = wordFrames(frames)
        dragAnchor = nil
        guard let index = Self.hitTest(point, frames: frames, maxHorizontalDistance: Self.tapTolerance) else {
            selection = nil
            return false
        }
        selection = index...index
        return true
    }

    mutating func beginDrag(at point: CGPoint, frames: [Int: CGRect]) {
        let frames = wordFrames(frames)
        let index = Self.hitTest(point, frames: frames) ?? Self.nearest(to: point, frames: frames)
        dragAnchor = index
        selection = index.map { $0...$0 }
    }

    mutating func updateDrag(to point: CGPoint, frames: [Int: CGRect]) {
        let frames = wordFrames(frames)
        guard let anchor = dragAnchor,
              let current = Self.hitTest(point, frames: frames) ?? Self.nearest(to: point, frames: frames)
        else { return }
        selection = min(anchor, current)...max(anchor, current)
    }

    /// Only frames of word tokens on this page: a stray frame for a space or for an index past the
    /// end can never become the selection.
    private func wordFrames(_ frames: [Int: CGRect]) -> [Int: CGRect] {
        frames.filter { page.tokens.indices.contains($0.key) && page.tokens[$0.key].isWord }
    }

    mutating func endDrag() {
        dragAnchor = nil
    }

    /// Select a token range directly (keyboard, VoiceOver), trimmed to start and end on words.
    /// Returns false, leaving the selection unchanged, if the range contains no words.
    @discardableResult
    mutating func select(_ range: ClosedRange<Int>) -> Bool {
        let words = range.clamped(to: 0...max(page.tokens.count - 1, 0)).filter { page.tokens[$0].isWord }
        guard !page.tokens.isEmpty, let first = words.first, let last = words.last else { return false }
        dragAnchor = nil
        selection = first...last
        return true
    }

    mutating func clear() {
        dragAnchor = nil
        selection = nil
    }

    // MARK: - Hit testing

    /// The word containing `point`, or else the nearest word on the same line within
    /// `maxHorizontalDistance`. Nil if no word's line contains the point.
    static func hitTest(_ point: CGPoint, frames: [Int: CGRect],
                        maxHorizontalDistance: CGFloat = .infinity) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (index, frame) in frames where frame.minY <= point.y && point.y <= frame.maxY {
            let distance = max(frame.minX - point.x, 0, point.x - frame.maxX)
            if distance == 0 { return index }
            if distance <= maxHorizontalDistance,
               best == nil || distance < best!.distance || (distance == best!.distance && index < best!.index) {
                best = (index, distance)
            }
        }
        return best?.index
    }

    /// The word whose frame is closest to `point` anywhere on the page (for drags between lines).
    static func nearest(to point: CGPoint, frames: [Int: CGRect]) -> Int? {
        frames.min { a, b in
            let da = distanceSquared(point, a.value), db = distanceSquared(point, b.value)
            return da == db ? a.key < b.key : da < db
        }?.key
    }

    private static func distanceSquared(_ point: CGPoint, _ rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }
}
