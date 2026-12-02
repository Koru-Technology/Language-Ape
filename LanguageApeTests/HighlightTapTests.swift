import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Tapping a word inside a highlighted study-list phrase selects the whole phrase.
struct HighlightTapTests {
    @Test func runCoversContiguousHighlight() {
        #expect(ReaderModel.highlightedRun(around: 5, highlighted: [3, 4, 5, 6, 7]) == 3...7)
        #expect(ReaderModel.highlightedRun(around: 3, highlighted: [3, 5]) == 3...3)
        #expect(ReaderModel.highlightedRun(around: 4, highlighted: [3, 5]) == nil)
    }

    @Test func tapInsideSavedPhraseSelectsThePhrase() async throws {
        let container = try ModelContainer.languageApe(inMemory: true)
        let story = Story(title: "Test")
        container.mainContext.insert(story)
        story.appendPage(text: "Dat heeft niets te maken met het weer.", imageData: nil)
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.revealMode = .immediate
        model.rebuildPage()
        let page = try #require(model.page)
        model.updateSavedTerms([SavedTerm(term: "te maken met", context: page.text)])

        // Lay the words out left to right on one line.
        var frames: [Int: CGRect] = [:]
        for (k, index) in page.wordIndices.enumerated() {
            frames[index] = CGRect(x: CGFloat(k) * 60, y: 0, width: 50, height: 20)
        }
        model.frames.frames = frames
        let maken = try #require(page.wordIndices.firstIndex { page.tokens[$0].text == "maken" })
        model.tap(at: CGPoint(x: CGFloat(maken) * 60 + 25, y: 10))
        await model.translationTask?.value
        #expect(model.selection?.selectedText == "te maken met")
        #expect(model.card?.source == "te maken met")

        // A word outside the highlight is still selected on its own.
        let weer = try #require(page.wordIndices.firstIndex { page.tokens[$0].text == "weer" })
        model.tap(at: CGPoint(x: CGFloat(weer) * 60 + 25, y: 10))
        #expect(model.selection?.selectedText == "weer")
    }
}
