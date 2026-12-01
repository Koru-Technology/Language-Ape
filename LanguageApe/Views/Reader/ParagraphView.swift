import SwiftUI

/// Word token frames in the reader's coordinate space, keyed by token index.
/// Deliberately not observable: frames update constantly and the view never renders from them.
final class FrameStore {
    var frames: [Int: CGRect] = [:]
}

/// One paragraph of a `ReaderPage`, laid out token by token so each word can be hit-tested.
struct ParagraphView: View {
    let page: ReaderPage
    let tokenIndices: [Int]
    let selection: ClosedRange<Int>?
    let underlined: Set<Int>
    let font: Font
    let lineSpacing: CGFloat
    let frames: FrameStore

    var body: some View {
        TokenFlowLayout(lineSpacing: lineSpacing) {
            ForEach(tokenIndices, id: \.self) { index in
                tokenView(index)
            }
        }
    }

    @ViewBuilder
    private func tokenView(_ index: Int) -> some View {
        let token = page.tokens[index]
        let isSelected = selection?.contains(index) == true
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
                .accessibilityAddTraits(.isButton)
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
