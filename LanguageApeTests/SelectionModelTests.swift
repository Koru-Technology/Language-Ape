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
    let spanish = ReaderPage(paragraphs: ["Hola mundo. ¿Qué tal?", "Segundo párrafo aquí."],
                             language: .spanish)

    @Test func pageStructure() {
        #expect(spanish.text == "Hola mundo. ¿Qué tal?\n\nSegundo párrafo aquí.")
        #expect(spanish.paragraphs.count == 2)
        let words = spanish.paragraphs.map { $0.filter { spanish.tokens[$0].isWord }.map { spanish.tokens[$0].text } }
        #expect(words == [["Hola", "mundo", "Qué", "tal"], ["Segundo", "párrafo", "aquí"]])
        // Separator tokens belong to no paragraph.
        let all = spanish.paragraphs.flatMap { $0 }
        #expect(!all.contains { spanish.tokens[$0].text.contains("\n") })
    }

    @Test func tapSelectsWordWithContext() {
        var model = SelectionModel(page: spanish)
        let frames = syntheticFrames(for: spanish)
        let hit = model.tap(at: point(paragraph: 0, word: 1), frames: frames)
        #expect(hit)
        #expect(model.selectedText == "mundo")
        #expect(model.context == "Hola mundo.")
        #expect(model.selection?.count == 1)
    }

    @Test func tapInGapSelectsNearestWordOnLine() {
        var model = SelectionModel(page: spanish)
        let frames = syntheticFrames(for: spanish)
        // Gap between word 0 (0..<50) and word 1 (60..<110): x = 57 is closer to word 1.
        let hit = model.tap(at: CGPoint(x: 57, y: 10), frames: frames)
        #expect(hit)
        #expect(model.selectedText == "mundo")
    }

    @Test func tapFarFromWordsClearsSelection() {
        var model = SelectionModel(page: spanish)
        let frames = syntheticFrames(for: spanish)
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
        var model = SelectionModel(page: spanish)
        let frames = syntheticFrames(for: spanish)
        model.beginDrag(at: point(paragraph: 0, word: 3), frames: frames)
        #expect(model.isDragging)
        model.updateDrag(to: point(paragraph: 1, word: 0), frames: frames)
        model.endDrag()
        #expect(!model.isDragging)
        #expect(model.selectedText == "tal? Segundo")
    }

    @Test func backwardDragKeepsOriginalPunctuation() {
        var model = SelectionModel(page: spanish)
        let frames = syntheticFrames(for: spanish)
        model.beginDrag(at: point(paragraph: 1, word: 2), frames: frames)
        model.updateDrag(to: point(paragraph: 0, word: 1), frames: frames)
        #expect(model.selectedText == "mundo. ¿Qué tal? Segundo párrafo aquí")
    }

    @Test func dragBetweenLinesUsesNearestWord() {
        var model = SelectionModel(page: spanish)
        let frames = syntheticFrames(for: spanish)
        model.beginDrag(at: point(paragraph: 0, word: 0), frames: frames)
        // Just below word 1 of line 0, in the gap between lines.
        model.updateDrag(to: CGPoint(x: 85, y: 22), frames: frames)
        #expect(model.selectedText == "Hola mundo")
    }

    @Test func clearResetsEverything() {
        var model = SelectionModel(page: spanish)
        let frames = syntheticFrames(for: spanish)
        model.beginDrag(at: point(paragraph: 0, word: 0), frames: frames)
        model.clear()
        #expect(model.selection == nil)
        #expect(!model.isDragging)
        #expect(model.selectedText == nil)
    }

    @Test func japaneseCrossParagraphSelectionHasNoSpace() {
        let page = ReaderPage(paragraphs: ["私は学生です。", "日本語を勉強しています。"], language: .japanese)
        var model = SelectionModel(page: page)
        let frames = syntheticFrames(for: page)
        let lastWordInSecond = page.paragraphs[1].filter { page.tokens[$0].isWord }.count - 1
        model.beginDrag(at: point(paragraph: 0, word: 0), frames: frames)
        model.updateDrag(to: point(paragraph: 1, word: lastWordInSecond), frames: frames)
        #expect(model.selectedText == "私は学生です。日本語を勉強しています")
    }

    @Test func singleNewlinesInsideParagraphBecomeSpaces() {
        let page = ReaderPage(paragraphs: ["Ik woon\nin Amsterdam."], language: .dutch)
        #expect(page.text == "Ik woon in Amsterdam.")
        #expect(page.paragraphs.count == 1)
    }

    @Test func savedTermsMatchOnWordBoundariesOnly() {
        let page = ReaderPage(paragraphs: ["El hotel es grande. el fin"], language: .spanish)
        let matched = page.tokenIndices(matching: ["el"])
        let texts = matched.sorted().map { page.tokens[$0].text }
        #expect(texts == ["El", "el"])
    }

    @Test func savedPhraseCoversInnerTokens() {
        let matched = spanish.tokenIndices(matching: ["Qué tal"])
        let texts = matched.sorted().map { spanish.tokens[$0].text }
        #expect(texts == ["Qué", " ", "tal"])
    }
}

struct SelectionModelDirectSelectTests {
    let page = ReaderPage(paragraphs: ["Hola, mundo bonito."], language: .spanish)

    @Test func selectTrimsRangeToWords() throws {
        var model = SelectionModel(page: page)
        let words = page.wordIndices
        let selected = model.select(0...page.tokens.count - 1)
        #expect(selected)
        #expect(model.selection == words.first!...words.last!)
        #expect(model.selectedText == "Hola, mundo bonito")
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
