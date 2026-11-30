import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// What the translation card shows for the current selection.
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

/// Bottom card with the selected text, its translation, the context sentence and actions.
struct TranslationCard: View {
    let content: TranslationCardContent
    let isSaved: Bool
    let onToggleSave: () -> Void
    let onRetry: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(content.source)
                    .font(.headline)
                    .lineLimit(3)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                actions
            }

            translationView

            if !content.context.isEmpty, content.context != content.source {
                Text(content.context)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 2)
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var translationView: some View {
        switch content.phase {
        case .selecting:
            Text("Release to translate")
                .font(.body)
                .foregroundStyle(.secondary)
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Translating…").foregroundStyle(.secondary)
            }
        case .translated(let text):
            Text(text)
                .font(.title3)
                .textSelection(.enabled)
        case .failed(let message):
            HStack {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Button("Retry", action: onRetry)
                    .buttonStyle(.bordered)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 4) {
            Button(action: onToggleSave) {
                Label(isSaved ? "Remove from Saved Words" : "Save Word",
                      systemImage: isSaved ? "star.fill" : "star")
            }
            .disabled(content.translation == nil && !isSaved)

            Button(action: copy) {
                Label("Copy Translation", systemImage: "doc.on.doc")
            }
            .disabled(content.translation == nil)

            Button(action: onClose) {
                Label("Close", systemImage: "xmark")
            }
            .keyboardShortcut(.cancelAction)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .imageScale(.large)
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
