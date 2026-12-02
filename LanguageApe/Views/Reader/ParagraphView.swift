import SwiftUI

/// Word token frames in the reader's coordinate space, keyed by token index.
/// Deliberately not observable: frames update constantly and the view never renders from them.
final class FrameStore {
    var frames: [Int: CGRect] = [:]
}

/// VoiceOver behavior for a paragraph read as one element (see `ReaderAccessibility`).
struct ParagraphAccessibility {
    /// "mercado: market" when the selection is in this paragraph.
    var value: String
    /// Step the selection through this paragraph's words: +1 or -1.
    var step: (Int) -> Void
    var translateSentence: () -> Void
    var translateParagraph: () -> Void
}

/// One paragraph of a `ReaderPage`, laid out token by token so each word can be hit-tested.
/// With `accessibility` set (VoiceOver), the paragraph is one element that reads as text;
/// otherwise every word is its own button.
struct ParagraphView: View {
    let page: ReaderPage
    let tokenIndices: [Int]
    let selection: ClosedRange<Int>?
    /// Highlighted like the selection: the other part of an accepted separable verb ("bel … op").
    var linked: Set<Int> = []
    let underlined: Set<Int>
    let font: Font
    let lineSpacing: CGFloat
    let frames: FrameStore
    var accessibility: ParagraphAccessibility? = nil

    var body: some View {
        let layout = TokenFlowLayout(lineSpacing: lineSpacing) {
            ForEach(tokenIndices, id: \.self) { index in
                tokenView(index)
            }
        }
        if let accessibility {
            layout
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ReaderAccessibility.label(of: page, tokenIndices: tokenIndices))
                .accessibilityValue(accessibility.value)
                .accessibilityHint("Swipe up or down to translate word by word.")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: accessibility.step(1)
                    case .decrement: accessibility.step(-1)
                    @unknown default: break
                    }
                }
                .accessibilityAction(named: "Translate Sentence", accessibility.translateSentence)
                .accessibilityAction(named: "Translate Paragraph", accessibility.translateParagraph)
        } else {
            layout
        }
    }

    @ViewBuilder
    private func tokenView(_ index: Int) -> some View {
        let token = page.tokens[index]
        let isSelected = selection?.contains(index) == true || linked.contains(index)
        let label = Text(token.text)
            .font(font)
            .foregroundStyle(.primary)
            .background {
                if isSelected {
                    Rectangle().fill(Color.accentColor.opacity(0.3))
                } else if underlined.contains(index) {
                    // Saved words/phrases, LingQ-style. Whitespace inside a saved phrase is
                    // included in `underlined`, so phrases read as one continuous highlight.
                    Rectangle().fill(Color.yellow.opacity(0.35))
                }
            }
            .layoutValue(key: IsWhitespaceToken.self, value: token.text.allSatisfy(\.isWhitespace))

        if token.isWord {
            label
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .accessibilityValue(underlined.contains(index) ? "Saved" : "")
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(ReaderView.coordinateSpace))
                } action: { frame in
                    frames.frames[index] = frame
                }
        } else {
            label.accessibilityHidden(true)
        }
    }
}
