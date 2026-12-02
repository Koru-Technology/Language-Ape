import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// "N% Comprehension": 100% minus the share of the page's words that are on the study list.
struct ComprehensionTests {
    private let page = ReaderPage(paragraphs: ["Ik bel haar morgen op.", "Ze lacht."])  // 7 words

    private func indices(of words: [String]) -> Set<Int> {
        Set(page.tokens.indices.filter { page.tokens[$0].isWord && words.contains(page.tokens[$0].text) })
    }

    @Test func nothingSaved() {
        #expect(ReaderModel.comprehension(of: page, highlighted: []) == 1)
    }

    @Test func someWordsSaved() throws {
        let value = try #require(ReaderModel.comprehension(of: page, highlighted: indices(of: ["bel", "lacht"])))
        #expect(abs(value - 5.0 / 7.0) < 0.0001)
        #expect(ReaderModel.percentText(value) == "71%")
    }

    @Test func spacesInsideSavedPhrasesDontCount() throws {
        // A saved phrase highlights its words and the spaces between them.
        let morgen = try #require(page.tokens.firstIndex { $0.text == "morgen" })
        let phrase = Set((morgen - 2)...morgen)   // "haar", " ", "morgen"
        #expect(page.tokens[morgen - 1].isWord == false)
        let value = try #require(ReaderModel.comprehension(of: page, highlighted: phrase))
        #expect(abs(value - 5.0 / 7.0) < 0.0001)
    }

    @Test func punctuationIsNotAWord() throws {
        let punctuation = Set(page.tokens.indices.filter { !page.tokens[$0].isWord })
        #expect(ReaderModel.comprehension(of: page, highlighted: punctuation) == 1)
        let all = Set(page.tokens.indices)
        #expect(ReaderModel.comprehension(of: page, highlighted: all) == 0)
    }

    @Test func emptyPageHasNoValue() {
        #expect(ReaderModel.comprehension(of: ReaderPage(paragraphs: []), highlighted: []) == nil)
        #expect(ReaderModel.comprehension(of: ReaderPage(paragraphs: ["…!"]), highlighted: []) == nil)
        #expect(ReaderModel.comprehension(of: nil, highlighted: []) == nil)
    }

    @Test func percentTextRoundsAndClamps() {
        #expect(ReaderModel.percentText(0) == "0%")
        #expect(ReaderModel.percentText(0.425) == "43%")
        #expect(ReaderModel.percentText(1) == "100%")
        #expect(ReaderModel.percentText(1.2) == "100%")
    }

    @Test func followsTheStudyListLive() throws {
        let container = try ModelContainer.languageApe(inMemory: true)
        let story = Story(title: "Test")
        container.mainContext.insert(story)
        story.appendPage(text: "Ik bel haar morgen op.", imageData: nil)
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        #expect(model.comprehension == 1)

        model.updateSavedTerms([SavedTerm(term: "morgen", context: "Ik bel haar morgen op.")])
        let one = try #require(model.comprehension)
        #expect(abs(one - 4.0 / 5.0) < 0.0001)

        model.updateSavedTerms([])
        #expect(model.comprehension == 1)
    }
}
