import Testing
@testable import LanguageApe

struct TokenizerTests {
    @Test(arguments: [
        (StudyLanguage.spanish, "¿Dónde está la biblioteca? Está al lado del café, ¡claro!"),
        (StudyLanguage.dutch, "Ik woon in Amsterdam. Het is een mooie stad, vind je niet?"),
        (StudyLanguage.japanese, "私は学生です。毎日、日本語を勉強しています。"),
    ])
    func tokensRebuildOriginal(language: StudyLanguage, text: String) {
        let tokens = Tokenizer.tokenize(text, language: language)
        #expect(tokens.map(\.text).joined() == text)
        // Ranges are contiguous and cover the whole string.
        #expect(tokens.first?.range.lowerBound == text.startIndex)
        #expect(tokens.last?.range.upperBound == text.endIndex)
        for (a, b) in zip(tokens, tokens.dropFirst()) {
            #expect(a.range.upperBound == b.range.lowerBound)
        }
    }

    @Test func japaneseIsSegmentedIntoWords() {
        let words = Tokenizer.tokenize("私は学生です", language: .japanese).filter(\.isWord)
        #expect(words.count >= 3)
        #expect(words.map(\.text).joined() == "私は学生です")
    }

    @Test func spanishWordsAndPunctuation() {
        let tokens = Tokenizer.tokenize("¿Qué tal, amigo?", language: .spanish)
        #expect(tokens.filter(\.isWord).map(\.text) == ["Qué", "tal", "amigo"])
        for token in tokens where token.text.allSatisfy({ $0.isPunctuation || $0.isWhitespace }) {
            #expect(!token.isWord)
        }
    }

    @Test func punctuationIsNotAWord() {
        for language in StudyLanguage.allCases {
            let tokens = Tokenizer.tokenize("Hola. 「はい」! ¿Sí?", language: language)
            for token in tokens where !token.text.contains(where: { $0.isLetter || $0.isNumber }) {
                #expect(!token.isWord, "\(token.text) should not be a word in \(language)")
            }
        }
    }

    @Test func whitespaceIsSeparateFromPunctuation() {
        let tokens = Tokenizer.tokenize("Hola, mundo", language: .spanish)
        #expect(tokens.map(\.text) == ["Hola", ",", " ", "mundo"])
    }

    @Test func emptyStringHasNoTokens() {
        #expect(Tokenizer.tokenize("", language: .dutch).isEmpty)
    }
}
