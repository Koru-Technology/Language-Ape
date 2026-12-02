import CoreGraphics
import Testing
@testable import LanguageApe

struct ParagraphAssemblerTests {
    /// A line whose box top is `top` (normalized, origin bottom-left) with the given height.
    private func line(_ text: String, top: CGFloat, height: CGFloat = 0.03) -> RecognizedLine {
        RecognizedLine(text: text, box: CGRect(x: 0.1, y: top - height, width: 0.8, height: height))
    }

    @Test func groupsLinesByVerticalGap() {
        let lines = [
            line("Eerste regel van de", top: 0.90),
            line("eerste alinea.", top: 0.86),
            line("Tweede alinea", top: 0.70),   // gap 0.13 > 1.5 × 0.03
            line("gaat hier verder.", top: 0.66),
        ]
        let paragraphs = ParagraphAssembler.paragraphs(from: lines, joinHyphens: true, separator: " ")
        #expect(paragraphs == ["Eerste regel van de eerste alinea.", "Tweede alinea gaat hier verder."])
    }

    @Test func sortsLinesTopToBottom() {
        let lines = [
            line("tweede regel", top: 0.86),
            line("Eerste regel", top: 0.90),
        ]
        let paragraphs = ParagraphAssembler.paragraphs(from: lines, joinHyphens: true, separator: " ")
        #expect(paragraphs == ["Eerste regel tweede regel"])
    }

    @Test func ignoresBlankLines() {
        let lines = [line("Hallo", top: 0.9), line("   ", top: 0.87), line("wereld", top: 0.86)]
        let paragraphs = ParagraphAssembler.paragraphs(from: lines, joinHyphens: true, separator: " ")
        #expect(paragraphs == ["Hallo wereld"])
    }

    @Test func emptyInputGivesNoParagraphs() {
        #expect(ParagraphAssembler.paragraphs(from: [], joinHyphens: true, separator: " ").isEmpty)
    }

    @Test func joinsWordSplitByHyphen() {
        let joined = ParagraphAssembler.joinLines(["Wij wonen in Ams-", "terdam sinds jaren."],
                                                  joinHyphens: true, separator: " ")
        #expect(joined == "Wij wonen in Amsterdam sinds jaren.")
    }

    @Test func keepsHyphenBeforeUppercase() {
        let joined = ParagraphAssembler.joinLines(["Ze reist naar Noord-", "Holland morgen."],
                                                  joinHyphens: true, separator: " ")
        #expect(joined == "Ze reist naar Noord- Holland morgen.")
    }

    @Test func keepsHyphenWhenJoiningDisabled() {
        let joined = ParagraphAssembler.joinLines(["Ams-", "terdam"], joinHyphens: false, separator: " ")
        #expect(joined == "Ams- terdam")
    }

    @Test func standaloneDashIsNotAHyphenation() {
        let joined = ParagraphAssembler.joinLines(["Hij zei —", "en toen ging hij weg."], joinHyphens: true, separator: " ")
        #expect(joined == "Hij zei — en toen ging hij weg.")
    }
}
