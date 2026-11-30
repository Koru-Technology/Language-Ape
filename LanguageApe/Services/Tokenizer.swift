import Foundation
import NaturalLanguage

/// A run of text inside a paragraph. Tokens cover the whole string with no gaps,
/// so joining every token's `text` gives back the original string exactly.
nonisolated struct Token: Hashable, Sendable {
    let range: Range<String.Index>
    let text: String
    let isWord: Bool
}

nonisolated enum Tokenizer {
    static func tokenize(_ string: String, language: StudyLanguage) -> [Token] {
        guard !string.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = string
        tokenizer.setLanguage(NLLanguage(language.code))

        var tokens: [Token] = []
        var cursor = string.startIndex

        func appendGap(upTo end: String.Index) {
            guard cursor < end else { return }
            // Split the gap into whitespace runs and non-whitespace runs (punctuation),
            // so line wrapping can happen at spaces.
            var runStart = cursor
            var runIsSpace = string[cursor].isWhitespace
            var i = cursor
            while i < end {
                let isSpace = string[i].isWhitespace
                if isSpace != runIsSpace {
                    tokens.append(Token(range: runStart..<i, text: String(string[runStart..<i]), isWord: false))
                    runStart = i
                    runIsSpace = isSpace
                }
                i = string.index(after: i)
            }
            tokens.append(Token(range: runStart..<end, text: String(string[runStart..<end]), isWord: false))
            cursor = end
        }

        tokenizer.enumerateTokens(in: string.startIndex..<string.endIndex) { range, _ in
            appendGap(upTo: range.lowerBound)
            let text = String(string[range])
            let isWord = text.contains { $0.isLetter || $0.isNumber }
            tokens.append(Token(range: range, text: text, isWord: isWord))
            cursor = range.upperBound
            return true
        }
        appendGap(upTo: string.endIndex)
        return tokens
    }

    /// The sentence in `string` that contains `range`, used as context for a saved word.
    static func sentence(containing range: Range<String.Index>, in string: String) -> String {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = string
        var start = range.lowerBound
        var end = range.upperBound
        let first = tokenizer.tokenRange(at: range.lowerBound)
        start = first.lowerBound
        if range.upperBound > range.lowerBound {
            let last = tokenizer.tokenRange(at: string.index(before: range.upperBound))
            end = max(end, last.upperBound)
        } else {
            end = max(end, first.upperBound)
        }
        return String(string[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
