import CoreGraphics
import Testing
@testable import LanguageApe

/// Line breaking: only at whitespace, so punctuation never starts a line on its own.
struct TokenFlowLayoutTests {
    private func size(_ width: CGFloat) -> CGSize { CGSize(width: width, height: 20) }

    @Test func periodMovesWithItsWord() throws {
        // "Ik eet messen." with room for "Ik eet messen" but not the period.
        let sizes = [size(20), size(5), size(30), size(5), size(60), size(5)]   // Ik, ' ', eet, ' ', messen, '.'
        let isSpace = [false, true, false, true, false, false]
        let result = TokenFlowLayout.arrange(sizes: sizes, isSpace: isSpace, maxWidth: 117, lineSpacing: 4)
        let messen = try #require(result.frames[4])
        let period = try #require(result.frames[5])
        #expect(messen.minY == period.minY, "The period must stay on the word's line")
        #expect(messen.minX == 0, "'messen.' wraps to the next line as a whole")
        #expect(messen.minY > 0)
    }

    @Test func openingPunctuationMovesWithTheNextWord() {
        let sizes = [size(80), size(5), size(5), size(40), size(5)]   // word, ' ', '(', woord, ')'
        let isSpace = [false, true, false, false, false]
        let result = TokenFlowLayout.arrange(sizes: sizes, isSpace: isSpace, maxWidth: 110, lineSpacing: 4)
        #expect(result.frames[2]?.minX == 0)
        #expect(result.frames[2]?.minY == result.frames[3]?.minY)
        #expect(result.frames[4]?.minY == result.frames[3]?.minY)
    }

    @Test func fittingTextStaysOnOneLine() {
        let sizes = [size(20), size(5), size(30), size(5)]
        let result = TokenFlowLayout.arrange(sizes: sizes, isSpace: [false, true, false, false],
                                             maxWidth: 200, lineSpacing: 4)
        #expect(Set(result.frames.compactMap { $0?.minY }) == [0])
        #expect(result.size.height == 20)
    }

    @Test func runLongerThanALineStillWraps() {
        let sizes = [size(80), size(80), size(80)]   // one long run with no spaces
        let result = TokenFlowLayout.arrange(sizes: sizes, isSpace: [false, false, false],
                                             maxWidth: 100, lineSpacing: 4)
        #expect(result.frames.compactMap { $0?.minY } == [0, 24, 48])
    }

    @Test func lineNeverStartsWithASpace() {
        let sizes = [size(90), size(5), size(30)]
        let result = TokenFlowLayout.arrange(sizes: sizes, isSpace: [false, true, false],
                                             maxWidth: 100, lineSpacing: 4)
        // The space ends the first line (or is dropped); it never begins the second.
        #expect(result.frames[1].map { $0.minX > 0 && $0.minY == 0 } ?? true)
        #expect(result.frames[2]?.minX == 0)
        #expect(result.frames[2]?.minY == 24)
    }
}
