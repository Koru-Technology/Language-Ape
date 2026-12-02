import SwiftUI

/// Marks a subview as whitespace so the layout can drop it at the start of a wrapped line.
nonisolated struct IsWhitespaceToken: LayoutValueKey {
    static let defaultValue = false
}

/// Lays tokens out left to right and wraps lines only at whitespace: a word and the punctuation
/// touching it ("messen.", "(woord)", "„zei") always move to the next line together. Spacing comes
/// only from whitespace tokens.
struct TokenFlowLayout: Layout {
    var lineSpacing: CGFloat = 4

    struct Cache {
        var sizes: [CGSize]
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(sizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache = makeCache(subviews: subviews)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let arrangement = Self.arrange(sizes: cache.sizes, isSpace: subviews.map { $0[IsWhitespaceToken.self] },
                                       maxWidth: maxWidth, lineSpacing: lineSpacing)
        return CGSize(width: maxWidth.isFinite ? maxWidth : arrangement.size.width,
                      height: arrangement.size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let arrangement = Self.arrange(sizes: cache.sizes, isSpace: subviews.map { $0[IsWhitespaceToken.self] },
                                       maxWidth: bounds.width, lineSpacing: lineSpacing)
        for (index, subview) in subviews.enumerated() {
            if let frame = arrangement.frames[index] {
                subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                              proposal: ProposedViewSize(frame.size))
            } else {
                // Dropped whitespace at a line edge: give it no space.
                subview.place(at: bounds.origin, proposal: .zero)
            }
        }
    }

    /// Frames relative to the layout's origin; nil for whitespace dropped at a line edge.
    /// Pure, so line breaking is unit-tested.
    nonisolated static func arrange(sizes: [CGSize], isSpace: [Bool], maxWidth: CGFloat, lineSpacing: CGFloat)
        -> (frames: [CGRect?], size: CGSize) {
        var frames: [CGRect?] = Array(repeating: nil, count: sizes.count)
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0

        func newLine() {
            y += lineHeight + lineSpacing
            x = 0
            lineHeight = 0
        }

        var index = 0
        while index < sizes.count {
            if isSpace[index] {
                // Never start a line with whitespace, and drop whitespace that would overflow.
                if x > 0 {
                    if x + sizes[index].width > maxWidth {
                        newLine()
                    } else {
                        frames[index] = CGRect(origin: CGPoint(x: x, y: y), size: sizes[index])
                        x += sizes[index].width
                        lineHeight = max(lineHeight, sizes[index].height)
                        widest = max(widest, x)
                    }
                }
                index += 1
                continue
            }

            // A run of tokens with no whitespace between them wraps as one unit.
            var end = index
            while end + 1 < sizes.count, !isSpace[end + 1] { end += 1 }
            let runWidth = sizes[index...end].reduce(0) { $0 + $1.width }
            if x > 0, x + runWidth > maxWidth { newLine() }

            for token in index...end {
                var size = sizes[token]
                // Only a run longer than a whole line is split, between its tokens.
                if x > 0, x + size.width > maxWidth { newLine() }
                size.width = min(size.width, maxWidth)
                frames[token] = CGRect(origin: CGPoint(x: x, y: y), size: size)
                x += size.width
                lineHeight = max(lineHeight, size.height)
                widest = max(widest, x)
            }
            index = end + 1
        }
        return (frames, CGSize(width: widest, height: y + lineHeight))
    }
}
