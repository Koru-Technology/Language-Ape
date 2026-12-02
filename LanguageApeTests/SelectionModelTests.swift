import CoreGraphics
import Testing
@testable import LanguageApe

/// Synthetic layout: paragraph p sits on its own line at y = p * 30 (height 20);
/// word k of a paragraph spans x = k*60 ..< k*60 + 50.
private func syntheticFrames(for page: ReaderPage) -> [Int: CGRect] {
    var frames: [Int: CGRect] = [:]
    for (p, indices) in page.paragraphs.enumerated() {
        let words = indices.filter { page.tokens[$0].isWord }
        for (k, index) in words.enumerated() {
            frames[index] = CGRect(x: CGFloat(k) * 60, y: CGFloat(p) * 30, width: 50, height: 20)
        }
    }
    return frames
}

/// Center of word k in paragraph p of the synthetic layout.
private func point(paragraph p: Int, word k: Int) -> CGPoint {
    CGPoint(x: CGFloat(k) * 60 + 25, y: CGFloat(p) * 30 + 10)
}

struct SelectionModelTests {
    let sample = ReaderPage(paragraphs: ["Hallo wereld. Hoe gaat het?", "Tweede alinea hier."])

    @Test func pageStructure() {
        #expect(sample.text == "Hallo wereld. Hoe gaat het?\n\nTweede alinea hier.")
        #expect(sample.paragraphs.count == 2)
        let words = sample.paragraphs.map { $0.filter { sample.tokens[$0].isWord }.map { sample.tokens[$0].text } }
        #expect(words == [["Hallo", "wereld", "Hoe", "gaat", "het"], ["Tweede", "alinea", "hier"]])
        // Separator tokens belong to no paragraph.
        let all = sample.paragraphs.flatMap { $0 }
        #expect(!all.contains { sample.tokens[$0].text.contains("\n") })
    }

    @Test func tapSelectsWordWithContext() {
        var model = SelectionModel(page: sample)
        let frames = syntheticFrames(for: sample)
        let hit = model.tap(at: point(paragraph: 0, word: 1), frames: frames)
        #expect(hit)
        #expect(model.selectedText == "wereld")
        #expect(model.context == "Hallo wereld.")
        #expect(model.selection?.count == 1)
    }

    @Test func tapInGapSelectsNearestWordOnLine() {
        var model = SelectionModel(page: sample)
        let frames = syntheticFrames(for: sample)
        // Gap between word 0 (0..<50) and word 1 (60..<110): x = 57 is closer to word 1.
        let hit = model.tap(at: CGPoint(x: 57, y: 10), frames: frames)
        #expect(hit)
        #expect(model.selectedText == "wereld")
    }

    @Test func tapFarFromWordsClearsSelection() {
        var model = SelectionModel(page: sample)
        let frames = syntheticFrames(for: sample)
        model.tap(at: point(paragraph: 0, word: 0), frames: frames)
        #expect(model.selection != nil)
        // Far to the right of the line.
        let hit = model.tap(at: CGPoint(x: 900, y: 10), frames: frames)
        #expect(!hit)
        #expect(model.selection == nil)
        // Between lines (y 20..<30 is empty).
        let hit2 = model.tap(at: CGPoint(x: 25, y: 25), frames: frames)
        #expect(!hit2)
        #expect(model.selection == nil)
    }

    @Test func forwardDragAcrossParagraphs() {
        var model = SelectionModel(page: sample)
        let frames = syntheticFrames(for: sample)
        model.beginDrag(at: point(paragraph: 0, word: 4), frames: frames)
        #expect(model.isDragging)
        model.updateDrag(to: point(paragraph: 1, word: 0), frames: frames)
        model.endDrag()
        #expect(!model.isDragging)
        #expect(model.selectedText == "het? Tweede")
    }

    @Test func backwardDragKeepsOriginalPunctuation() {
        var model = SelectionModel(page: sample)
        let frames = syntheticFrames(for: sample)
        model.beginDrag(at: point(paragraph: 1, word: 2), frames: frames)
        model.updateDrag(to: point(paragraph: 0, word: 1), frames: frames)
        #expect(model.selectedText == "wereld. Hoe gaat het? Tweede alinea hier")
    }

    @Test func dragBetweenLinesUsesNearestWord() {
        var model = SelectionModel(page: sample)
        let frames = syntheticFrames(for: sample)
        model.beginDrag(at: point(paragraph: 0, word: 0), frames: frames)
        // Just below word 1 of line 0, in the gap between lines.
        model.updateDrag(to: CGPoint(x: 85, y: 22), frames: frames)
        #expect(model.selectedText == "Hallo wereld")
    }

    @Test func clearResetsEverything() {
        var model = SelectionModel(page: sample)
        let frames = syntheticFrames(for: sample)
        model.beginDrag(at: point(paragraph: 0, word: 0), frames: frames)
        model.clear()
        #expect(model.selection == nil)
        #expect(!model.isDragging)
        #expect(model.selectedText == nil)
    }

    @Test func crossParagraphSelectionJoinsWithASpace() {
        let page = ReaderPage(paragraphs: ["Ik woon hier.", "Jij woont daar."])
        var model = SelectionModel(page: page)
        let frames = syntheticFrames(for: page)
        model.beginDrag(at: point(paragraph: 0, word: 0), frames: frames)
        model.updateDrag(to: point(paragraph: 1, word: 2), frames: frames)
        #expect(model.selectedText == "Ik woon hier. Jij woont daar")
    }

    @Test func singleNewlinesInsideParagraphBecomeSpaces() {
        let page = ReaderPage(paragraphs: ["Ik woon\nin Amsterdam."])
        #expect(page.text == "Ik woon in Amsterdam.")
        #expect(page.paragraphs.count == 1)
    }

    @Test func savedTermsMatchOnWordBoundariesOnly() {
        let page = ReaderPage(paragraphs: ["Het hotel is groot. het einde"])
        let matched = page.tokenIndices(matching: ["het"])
        let texts = matched.sorted().map { page.tokens[$0].text }
        #expect(texts == ["Het", "het"])
    }

    @Test func savedPhraseCoversInnerTokens() {
        let matched = sample.tokenIndices(matching: ["gaat het"])
        let texts = matched.sorted().map { sample.tokens[$0].text }
        #expect(texts == ["gaat", " ", "het"])
    }
}

struct SelectionModelDirectSelectTests {
    let page = ReaderPage(paragraphs: ["Hallo, mooie wereld."])

    @Test func selectTrimsRangeToWords() throws {
        var model = SelectionModel(page: page)
        let words = page.wordIndices
        let selected = model.select(0...page.tokens.count - 1)
        #expect(selected)
        #expect(model.selection == words.first!...words.last!)
        #expect(model.selectedText == "Hallo, mooie wereld")
    }

    @Test func selectWithoutWordsKeepsSelection() throws {
        var model = SelectionModel(page: page)
        let word = page.wordIndices[1]
        model.select(word...word)
        let comma = try #require(page.tokens.firstIndex { $0.text == "," })
        let selected = model.select(comma...comma)
        #expect(!selected)
        #expect(model.selection == word...word)
    }

    @Test func selectClampsOutOfRangeBounds() {
        var model = SelectionModel(page: page)
        let selected = model.select(2...10_000)
        #expect(selected)
        #expect(model.selection?.upperBound == page.wordIndices.last)
    }
}
