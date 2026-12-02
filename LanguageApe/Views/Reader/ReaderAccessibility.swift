import Foundation
import NaturalLanguage

/// VoiceOver support for the reader, as pure logic.
///
/// With VoiceOver on, each paragraph is one element that reads naturally as text, instead of one
/// element per word. Swiping up/down (the adjustable action) steps the selection through the
/// paragraph's words and translates each one; custom actions translate the current sentence or the
/// whole paragraph. Without VoiceOver, words stay individual buttons (Voice Control, UI tests).
nonisolated enum ReaderAccessibility {
    /// Defaults key that forces paragraph elements without VoiceOver (UI tests:
    /// `-readerParagraphAccessibility YES`).
    static let paragraphModeKey = "readerParagraphAccessibility"

    /// The paragraph's text as VoiceOver should read it.
    static func label(of page: ReaderPage, tokenIndices: [Int]) -> String {
        guard let range = wordSpan(of: page, tokenIndices: tokenIndices) else { return "" }
        return page.text(for: range)
    }

    /// The paragraph's sentences, as token ranges that start and end on words.
    static func sentences(of page: ReaderPage, tokenIndices: [Int]) -> [ClosedRange<Int>] {
        let words = tokenIndices.filter { page.tokens[$0].isWord }
        guard let first = words.first, let last = words.last else { return [] }
        let span = page.tokens[first].range.lowerBound..<page.tokens[last].range.upperBound

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = page.text
        tokenizer.setLanguage(NLLanguage(page.language.code))
        var result: [ClosedRange<Int>] = []
        tokenizer.enumerateTokens(in: span) { sentence, _ in
            let inside = words.filter { sentence.contains(page.tokens[$0].range.lowerBound) }
            if let start = inside.first, let end = inside.last { result.append(start...end) }
            return true
        }
        return result.isEmpty ? [first...last] : result
    }

    /// The sentence containing `selection`, or the first sentence when nothing in this paragraph
    /// is selected.
    static func sentence(containing selection: ClosedRange<Int>?, in sentences: [ClosedRange<Int>]) -> ClosedRange<Int>? {
        guard let selection else { return sentences.first }
        return sentences.first { $0.contains(selection.lowerBound) } ?? sentences.first
    }

    /// The paragraph element's value: the selected text and, once it arrives, its translation, when
    /// the selection is in this paragraph.
    static func value(selection: ClosedRange<Int>?, tokenIndices: [Int],
                      source: String?, translation: String?) -> String {
        guard let selection, let source, let first = tokenIndices.first, let last = tokenIndices.last,
              selection.lowerBound >= first, selection.upperBound <= last else { return "" }
        return translation.map { "\(source): \($0)" } ?? source
    }

    private static func wordSpan(of page: ReaderPage, tokenIndices: [Int]) -> ClosedRange<Int>? {
        let words = tokenIndices.filter { page.tokens[$0].isWord }
        guard let first = words.first, let last = words.last else { return nil }
        return first...last
    }
}

/// Layout decisions for the reader that don't need a view.
nonisolated enum ReaderLayout {
    static let minZoom: CGFloat = 1
    static let maxZoom: CGFloat = 4

    /// The original photo shows in a panel beside the text only on wide layouts (Mac, iPad full
    /// width), when the page has a photo and the user turned the panel on. Otherwise it's a sheet.
    static func showsPhotoPanel(isWide: Bool, hasPhoto: Bool, panelEnabled: Bool) -> Bool {
        isWide && hasPhoto && panelEnabled
    }

    static func clampZoom(_ zoom: CGFloat) -> CGFloat {
        min(max(zoom, minZoom), maxZoom)
    }
}
