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
    /// Translation of the whole context sentence, once the user asks for it. Nil until then.
    var sentence: Phase? = nil

    var translation: String? {
        if case .translated(let text) = phase { return text }
        return nil
    }

    var sentenceTranslation: String? {
        if case .translated(let text) = sentence { return text }
        return nil
    }

    /// Whether the context sentence says more than the selection itself.
    var canTranslateSentence: Bool {
        let key = { (text: String) in
            text.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        return !key(context).isEmpty && key(context) != key(source)
    }
}

/// Compact tooltip: the translation and a save star on top, then a small row of actions
/// (speak, translate the sentence, look up), then the sentence translation when requested.
/// The source text is not repeated, since it's highlighted right next to the bubble.
struct TranslationPopover: View {
    let content: TranslationCardContent
    let isSaved: Bool
    let onToggleSave: () -> Void
    let onRetry: () -> Void
    var onSpeak: () -> Void = {}
    var onSpeakSentence: () -> Void = {}
    var onToggleSentence: () -> Void = {}
    var onStopSpeaking: () -> Void = {}

    @State private var hasDefinition = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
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
            if content.phase != .selecting {
                actions
            }
            if let sentence = content.sentence {
                sentenceView(sentence)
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
                Button("Copy Translation", systemImage: "doc.on.doc") { copy(content.translation) }
            }
            if let sentence = content.sentenceTranslation {
                Button("Copy Sentence Translation", systemImage: "doc.on.doc") { copy(sentence) }
            }
        }
        .task(id: content.source) {
            hasDefinition = DictionaryLookup.hasDefinition(for: content.source)
        }
        .onChange(of: content.source) { onStopSpeaking() }
        .onDisappear(perform: onStopSpeaking)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Translation")
        .accessibilityIdentifier("translationPopover")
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
                .accessibilityIdentifier("translationText")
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

    /// Speak (tap: the selection; hold or menu: the whole sentence), translate the sentence, look up.
    private var actions: some View {
        HStack(spacing: 16) {
            Menu {
                Button("Speak Selection", systemImage: "speaker.wave.2", action: onSpeak)
                if !content.context.isEmpty {
                    Button("Speak Sentence", systemImage: "text.bubble", action: onSpeakSentence)
                }
            } label: {
                Label("Speak", systemImage: "speaker.wave.2")
            } primaryAction: {
                onSpeak()
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityIdentifier("speakButton")

            if content.canTranslateSentence {
                Button(action: onToggleSentence) {
                    Label(content.sentenceTranslation == nil ? "Translate Sentence" : "Hide Sentence Translation",
                          systemImage: content.sentenceTranslation == nil ? "text.quote" : "text.quote.rtl")
                }
                .accessibilityIdentifier("translateSentenceButton")
            }

            if hasDefinition {
                Button(action: lookUp) {
                    Label("Look Up", systemImage: "character.book.closed")
                }
                .accessibilityIdentifier("lookUpButton")
            }
            Spacer(minLength: 0)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .imageScale(.medium)
    }

    @ViewBuilder
    private func sentenceView(_ phase: TranslationCardContent.Phase) -> some View {
        Divider()
        switch phase {
        case .selecting, .loading:
            ProgressView().controlSize(.small)
        case .translated(let text):
            Text(text)
                .accessibilityIdentifier("sentenceTranslationText")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .accessibilityIdentifier("sentenceTranslationError")
        }
    }

    private func lookUp() {
        #if os(iOS)
        DictionaryLookup.present(content.source)
        #else
        DictionaryLookup.open(content.source)
        #endif
    }

    private func copy(_ text: String?) {
        guard let text else { return }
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
