import Foundation
import SwiftUI
import Testing
@testable import LanguageApe

struct SavedWordDisplayTests {
    // MARK: - Search

    @Test func emptyQueryMatchesEverything() {
        #expect(SavedWordDisplay.matches("  ", term: "markt", translation: "market", note: ""))
    }

    @Test(arguments: ["mark", "MARKET", "food", "Márkt"])
    func queryMatchesTermTranslationOrNote(_ query: String) {
        #expect(SavedWordDisplay.matches(query, term: "markt", translation: "market", note: "Where food is sold"))
    }

    @Test func unrelatedQueryDoesNotMatch() {
        #expect(!SavedWordDisplay.matches("oma", term: "markt", translation: "market", note: "food"))
    }

    // MARK: - Context

    @Test func highlightsTheSavedWordInItsSentence() {
        let saved = SavedTerm(term: "oma", lemma: "oma", context: "Sanne gaat met haar oma naar de markt.")
        let (text, ranges) = SavedWordDisplay.highlightedRanges(of: saved)
        #expect(ranges.map { String(text[$0]) } == ["oma"])
    }

    @Test func phraseIsOneRunWithoutEdgeSpaces() {
        let saved = SavedTerm(term: "naar huis", lemma: "", context: "Hij loopt naar huis.")
        let (text, ranges) = SavedWordDisplay.highlightedRanges(of: saved)
        #expect(ranges.map { String(text[$0]) } == ["naar huis"])
    }

    @Test func highlightsOtherFormsOfTheWordToo() {
        let saved = SavedTerm(term: "loopt", lemma: "", context: "Hij loopt snel, maar gisteren liep hij langzaam.")
        let (text, ranges) = SavedWordDisplay.highlightedRanges(of: saved)
        #expect(ranges.map { String(text[$0]) } == ["loopt", "liep"])
    }

    @Test func attributedContextMarksHighlightBold() {
        let saved = SavedTerm(term: "oma", lemma: "oma", context: "Ze gaat met haar oma.")
        let attributed = SavedWordDisplay.highlightedContext(of: saved)
        #expect(String(attributed.characters) == "Ze gaat met haar oma.")
        let bold = attributed.runs
            .filter { $0.inlinePresentationIntent == .stronglyEmphasized }
            .map { String(attributed[$0.range].characters) }
        #expect(bold == ["oma"])
    }

    @Test func missingTermLeavesContextPlain() {
        let saved = SavedTerm(term: "hond", lemma: "hond", context: "Ze gaat met haar oma.")
        let attributed = SavedWordDisplay.highlightedContext(of: saved)
        #expect(attributed.runs.allSatisfy { $0.inlinePresentationIntent == nil })
    }
}
