import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// What the translation popover shows for the current selection.
struct TranslationCardContent: Equatable {
    enum Phase: Equatable {
        /// The selection is still changing (drag in progress).
        case selecting
        case loading
        case translated(String)
        case failed(String)
    }

    var source: String
    var context: String
    var phase: Phase

    var translation: String? {
        if case .translated(let text) = phase { return text }
        return nil
    }
}

/// Compact tooltip with the translation of the selected text and a save star.
/// The source text is not repeated, since it's highlighted right next to the bubble.
struct TranslationPopover: View {
    let content: TranslationCardContent
    let isSaved: Bool
    let onToggleSave: () -> Void
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            translationView
            if content.translation != nil || isSaved {
                Button(action: onToggleSave) {
                    Label(isSaved ? "Remove from Saved Words" : "Save Word",
                          systemImage: isSaved ? "star.fill" : "star")
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .imageScale(.large)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.separator, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .contextMenu {
            if content.translation != nil {
                Button("Copy Translation", systemImage: "doc.on.doc", action: copy)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Translation")
    }

    @ViewBuilder
    private var translationView: some View {
        switch content.phase {
        case .selecting:
            Text("Release to translate")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .loading:
            ProgressView().controlSize(.small)
        case .translated(let text):
            Text(text)
                .font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        case .failed(let message):
            HStack(spacing: 8) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Button("Retry", action: onRetry)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    private func copy() {
        guard let text = content.translation else { return }
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

/// Places a single subview just above `anchor` (centered on it and clamped to the container),
/// or below it when there isn't room above `visibleTop`.
struct TooltipPlacement: Layout {
    var anchor: CGRect
    /// Top of the visible region, in this layout's coordinate space.
    var visibleTop: CGFloat
    var gap: CGFloat = 8
    var maxWidth: CGFloat = 320

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let bubble = subviews.first else { return }
        let width = min(bounds.width, maxWidth)
        let size = bubble.sizeThatFits(ProposedViewSize(width: width, height: nil))

        let x = min(max(anchor.midX - size.width / 2, 0), max(bounds.width - size.width, 0))
        let aboveY = anchor.minY - gap - size.height
        let y = aboveY >= visibleTop ? aboveY : anchor.maxY + gap

        bubble.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y),
                     anchor: .topLeading,
                     proposal: ProposedViewSize(size))
    }
}
