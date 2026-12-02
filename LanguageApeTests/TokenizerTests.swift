import Testing
@testable import LanguageApe

struct TokenizerTests {
    @Test(arguments: [
        "Ik woon in Amsterdam. Het is een mooie stad, vind je niet?",
        "Waar is de bibliotheek? Naast het café, natuurlijk!",
        "Ze zei: \u{201C}Het is 's avonds koud.\u{201D}",
    ])
    func tokensRebuildOriginal(text: String) {
        let tokens = Tokenizer.tokenize(text)
        #expect(tokens.map(\.text).joined() == text)
        // Ranges are contiguous and cover the whole string.
        #expect(tokens.first?.range.lowerBound == text.startIndex)
        #expect(tokens.last?.range.upperBound == text.endIndex)
        for (a, b) in zip(tokens, tokens.dropFirst()) {
            #expect(a.range.upperBound == b.range.lowerBound)
        }
    }

    @Test func dutchWordsAndPunctuation() {
        let tokens = Tokenizer.tokenize("Hoe gaat het, vriend?")
        #expect(tokens.filter(\.isWord).map(\.text) == ["Hoe", "gaat", "het", "vriend"])
        for token in tokens where token.text.allSatisfy({ $0.isPunctuation || $0.isWhitespace }) {
            #expect(!token.isWord)
        }
    }

    @Test func punctuationIsNotAWord() {
        let tokens = Tokenizer.tokenize("Hallo. (Ja)! Echt?")
        for token in tokens where !token.text.contains(where: { $0.isLetter || $0.isNumber }) {
            #expect(!token.isWord, "\(token.text) should not be a word")
        }
    }

    @Test func whitespaceIsSeparateFromPunctuation() {
        let tokens = Tokenizer.tokenize("Hallo, wereld")
        #expect(tokens.map(\.text) == ["Hallo", ",", " ", "wereld"])
    }

    @Test func accentedWordsStayWhole() {
        let words = Tokenizer.tokenize("Wij gaan naar het café en drinken één kopje thee.").filter(\.isWord).map(\.text)
        #expect(words.contains("café"))
        #expect(words.contains("één"))
    }

    @Test func emptyStringHasNoTokens() {
        #expect(Tokenizer.tokenize("").isEmpty)
    }
}
