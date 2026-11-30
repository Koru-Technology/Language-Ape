import SwiftUI

/// Marks a subview as whitespace so the layout can drop it at the start of a wrapped line.
nonisolated struct IsWhitespaceToken: LayoutValueKey {
    static let defaultValue = false
}

/// Lays tokens out left to right and wraps lines between tokens. Spacing comes only from
/// whitespace tokens, so text without spaces (Japanese) packs tightly.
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
        let arrangement = arrange(maxWidth: maxWidth, subviews: subviews, sizes: cache.sizes)
        return CGSize(width: maxWidth.isFinite ? maxWidth : arrangement.size.width,
                      height: arrangement.size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let arrangement = arrange(maxWidth: bounds.width, subviews: subviews, sizes: cache.sizes)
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
    private func arrange(maxWidth: CGFloat, subviews: Subviews, sizes: [CGSize])
        -> (frames: [CGRect?], size: CGSize) {
        var frames: [CGRect?] = Array(repeating: nil, count: subviews.count)
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0

        for index in subviews.indices {
            let isSpace = subviews[index][IsWhitespaceToken.self]
            var size = sizes[index]

            if isSpace {
                // Never start a line with whitespace, and drop whitespace that would overflow.
                if x == 0 { continue }
                if x + size.width > maxWidth {
                    y += lineHeight + lineSpacing
                    x = 0
                    lineHeight = 0
                    continue
                }
            } else if x > 0, x + size.width > maxWidth {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }

            size.width = min(size.width, maxWidth)
            frames[index] = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, x)
        }
        return (frames, CGSize(width: widest, height: y + lineHeight))
    }
}
