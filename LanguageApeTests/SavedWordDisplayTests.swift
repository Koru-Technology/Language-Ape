import Foundation
import SwiftUI
import Testing
@testable import LanguageApe

struct SavedWordDisplayTests {
    // MARK: - Search

    @Test func emptyQueryMatchesEverything() {
        #expect(SavedWordDisplay.matches("  ", term: "mercado", translation: "market", note: ""))
    }

    @Test(arguments: ["merc", "MARK", "food", "Mercádo"])
    func queryMatchesTermTranslationOrNote(_ query: String) {
        #expect(SavedWordDisplay.matches(query, term: "mercado", translation: "market", note: "Where food is sold"))
    }

    @Test func unrelatedQueryDoesNotMatch() {
        #expect(!SavedWordDisplay.matches("abuela", term: "mercado", translation: "market", note: "food"))
    }

    // MARK: - Context

    @Test func highlightsTheSavedWordInItsSentence() {
        let saved = SavedTerm(term: "abuela", lemma: "abuela", context: "María va al mercado con su abuela.")
        let (text, ranges) = SavedWordDisplay.highlightedRanges(of: saved, language: .spanish)
        #expect(ranges.map { String(text[$0]) } == ["abuela"])
    }

    @Test func phraseIsOneRunWithoutEdgeSpaces() {
        let saved = SavedTerm(term: "naar huis", lemma: "", context: "Hij loopt naar huis.")
        let (text, ranges) = SavedWordDisplay.highlightedRanges(of: saved, language: .dutch)
        #expect(ranges.map { String(text[$0]) } == ["naar huis"])
    }

    @Test func highlightsOtherFormsOfTheWordToo() {
        let saved = SavedTerm(term: "loopt", lemma: "", context: "Hij loopt snel, maar gisteren liep hij langzaam.")
        let (text, ranges) = SavedWordDisplay.highlightedRanges(of: saved, language: .dutch)
        #expect(ranges.map { String(text[$0]) } == ["loopt", "liep"])
    }

    @Test func attributedContextMarksHighlightBold() {
        let saved = SavedTerm(term: "abuela", lemma: "abuela", context: "Va con su abuela.")
        let attributed = SavedWordDisplay.highlightedContext(of: saved, language: .spanish)
        #expect(String(attributed.characters) == "Va con su abuela.")
        let bold = attributed.runs
            .filter { $0.inlinePresentationIntent == .stronglyEmphasized }
            .map { String(attributed[$0.range].characters) }
        #expect(bold == ["abuela"])
    }

    @Test func missingTermLeavesContextPlain() {
        let saved = SavedTerm(term: "perro", lemma: "perro", context: "Va con su abuela.")
        let attributed = SavedWordDisplay.highlightedContext(of: saved, language: .spanish)
        #expect(attributed.runs.allSatisfy { $0.inlinePresentationIntent == nil })
    }
}
