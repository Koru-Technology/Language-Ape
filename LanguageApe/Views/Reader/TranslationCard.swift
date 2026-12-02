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
    /// Separable verbs in the context sentence, listed under its translation.
    var sentenceKeyPhrases: [KeyPhrase] = []
    /// What the lexicon knows about the selected word (de/het, forms, separable verb, compound).
    var insight: WordInsight? = nil
    /// False while the popover hides the translation behind the book button (`PopoverRevealMode.hidden`).
    var isRevealed = true
    /// True after the pencil: `source` is text the learner typed, not the selection.
    var isEdited = false
    /// The star was tapped before the translation arrived; the word is saved when it does.
    var savePending = false
    /// True in the separable-verb reading: `source` is then the infinitive ("opbellen") rather than
    /// the tapped word.
    var usesSeparableVerb: Bool { insight?.reading == .separable }
    /// True in the idiom reading: `source` is the idiom and the translation its dictionary meaning.
    var usesIdiom: Bool { insight?.reading == .idiom }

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
    var onAcceptSeparable: () -> Void = {}
    /// "Showing opbellen · Show belt only" ↔ "Show as opbellen".
    var onToggleSeparable: () -> Void = {}
    /// The idiom line: switch to the idiom, or back to the word.
    var onToggleIdiom: () -> Void = {}
    /// The book button (hidden mode): show the translation and details.
    var onReveal: () -> Void = {}
    /// The pencil's Done (or Enter): translate the edited word or phrase instead.
    var onEdit: (String) -> Void = { _ in }

    @State private var isEditing = false
    @State private var draft = ""
    @FocusState private var editorFocused: Bool

    @State private var hasDefinition = false

    var body: some View {
        Group {
            if isEditing {
                editor
            } else if content.isRevealed || content.phase == .selecting {
                revealedBody
            } else {
                hiddenBody
            }
        }
        .onChange(of: content.source) { isEditing = false }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.separator, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .contextMenu {
            if content.isRevealed, content.translation != nil {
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

    /// Hidden mode, before the book is tapped: only the study-list star and the book button, so the
    /// learner can try to recall the meaning first.
    private var hiddenBody: some View {
        HStack(spacing: 16) {
            starButton
            editButton
            Button(action: onReveal) {
                Label("Show Translation", systemImage: "book")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .imageScale(.large)
            .keyboardShortcut(.return, modifiers: [])
            .accessibilityIdentifier("revealButton")
            #if os(macOS)
            // Space reveals too.
            Button("Show Translation", action: onReveal)
                .keyboardShortcut(.space, modifiers: [])
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
            #endif
        }
    }

    /// The pencil: edit the word or phrase in place (fix an OCR error, type the dictionary form).
    private var editButton: some View {
        Button {
            draft = content.source
            isEditing = true
            editorFocused = true
        } label: {
            Label("Edit Word", systemImage: "pencil")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .imageScale(.large)
        .accessibilityIdentifier("editButton")
    }

    /// The pencil's text field: Done or Enter confirms, Escape (Mac) or the cancel button cancels.
    private var editor: some View {
        HStack(spacing: 8) {
            TextField("Word or phrase", text: $draft)
                .textFieldStyle(.roundedBorder)
                .focused($editorFocused)
                .onSubmit(confirmEdit)
                .submitLabel(.done)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .frame(minWidth: 160)
                .accessibilityIdentifier("editField")
            Button("Done", action: confirmEdit)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("editDone")
            Button {
                isEditing = false
            } label: {
                Label("Cancel Editing", systemImage: "xmark.circle.fill")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("editCancel")
        }
        .onAppear { editorFocused = true }
    }

    private func confirmEdit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        isEditing = false
        guard !text.isEmpty, text != content.source else { return }
        onEdit(text)
    }

    /// Add to or remove from the study list; a spinner while a save waits for its translation.
    @ViewBuilder
    private var starButton: some View {
        if content.savePending {
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel("Adding to Study List")
        } else {
            Button(action: onToggleSave) {
                Label(isSaved ? "Remove from Study List" : "Add to Study List",
                      systemImage: isSaved ? "star.fill" : "star")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .imageScale(.large)
            .accessibilityIdentifier("star")
        }
    }

    private var revealedBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let insight = content.insight, content.phase != .selecting {
                headword(insight)
            }
            HStack(alignment: .center, spacing: 10) {
                translationView
                if content.phase != .selecting {
                    editButton
                }
                if content.translation != nil || isSaved || content.savePending {
                    starButton
                }
            }
            if let insight = content.insight, content.phase != .selecting {
                insightDetails(insight)
            }
            if content.phase != .selecting {
                actions
            }
            if let sentence = content.sentence {
                sentenceView(sentence)
            }
            if content.phase != .selecting, let url = content.insight?.attributionURL {
                Link("Wiktionary · CC BY-SA 4.0", destination: url)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .accessibilityIdentifier("lexiconAttribution")
            }
        }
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

    // MARK: - Lexicon insight

    /// The dictionary line: "het huis · huizen · huisje", "lopen · liep · gelopen · zijn", "→ groot".
    @ViewBuilder
    private func headword(_ insight: WordInsight) -> some View {
        let verbParts = insight.verbParts
        if insight.reading == .idiom, let idiom = insight.idiom?.idiom {
            HStack(spacing: 6) {
                Text(idiom.phrase)
                    .fixedSize(horizontal: false, vertical: true)
                badge("idiom")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("insightHeadword")
        } else if !verbParts.isEmpty {
            HStack(spacing: 6) {
                Text(verbParts.joined(separator: " · "))
                    .fixedSize(horizontal: false, vertical: true)
                if insight.shownEntry?.isSeparable == true {
                    badge("separable")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("insightHeadword")
        } else if !insight.shownArticles.isEmpty {
            let parts = insight.nounParts.isEmpty ? [] : insight.nounParts
            Text("\(Self.articleText(insight.shownArticles, guess: insight.articleIsGuess))\(parts.isEmpty ? "" : " " + parts.joined(separator: " · "))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Self.articleAccessibilityLabel(insight))
                .accessibilityIdentifier("insightHeadword")
        } else if !insight.nounParts.isEmpty {
            // A noun the lexicon has no article for (rare): still show its forms.
            Text(insight.nounParts.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("insightHeadword")
        } else if let lemma = insight.lemmaNote {
            Text("→ \(lemma)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("insightHeadword")
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(.quaternary, in: Capsule())
    }

    /// Separable suggestion or toggle, idiom line, doublet note, compound parts and de/het hint.
    @ViewBuilder
    private func insightDetails(_ insight: WordInsight) -> some View {
        if let meaning = insight.meaningText {
            Text(meaning)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("dictionaryMeaning")
        }
        keyPhraseList(insight.keyPhrases)
        if let suggestion = insight.separableSuggestion {
            Button(action: onAcceptSeparable) {
                Label(suggestion, systemImage: "arrow.triangle.merge")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityIdentifier("separableSuggestion")
        }
        if let toggle = insight.separableToggleText {
            Button(action: onToggleSeparable) {
                Label(toggle, systemImage: insight.reading == .separable
                      ? "arrow.triangle.branch" : "arrow.triangle.merge")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("separableToggle")
        }
        if let idiomLine = insight.idiomLineText {
            Button(action: onToggleIdiom) {
                Label(idiomLine, systemImage: insight.reading == .idiom ? "arrow.uturn.backward" : "quote.bubble")
                    .font(.caption)
                    .multilineTextAlignment(.leading)
                    .lineLimit(insight.reading == .idiom ? 1 : 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("idiomLine")
        }
        if insight.reading == .word {
            wordDetails(insight)
        }
    }

    /// "klaar te spelen → klaarspelen: to manage to get done", one line per separable verb.
    @ViewBuilder
    private func keyPhraseList(_ phrases: [KeyPhrase]) -> some View {
        ForEach(phrases, id: \.self) { phrase in
            Label(phrase.displayText, systemImage: "arrow.triangle.merge")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(phrase.displayText)
                .accessibilityIdentifier("keyPhrase")
        }
    }

    /// Details that only describe the tapped word itself.
    @ViewBuilder
    private func wordDetails(_ insight: WordInsight) -> some View {
        if insight.articles.count > 1, !insight.articleIsGuess {
            Text("Both \(insight.articles[0].rawValue) and \(insight.articles[1].rawValue) are correct.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if let compound = insight.compoundText {
            Text(compound)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("compoundParts")
        }
        if let hint = insight.hint {
            Label(WordInsightBuilder.hintText(for: hint), systemImage: "lightbulb")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("articleHint")
        }
    }

    /// "het" bold in the accent color (learners most often get het-words wrong); "de" plain.
    /// Doublets read "de/het", preferred first; guesses are prefixed with "probably".
    static func articleText(_ articles: [Article], guess: Bool) -> Text {
        let styled = articles.map { article -> Text in
            switch article {
            case .het: Text(article.rawValue).bold().foregroundStyle(Color.accentColor)
            case .de: Text(article.rawValue).fontWeight(.medium).foregroundStyle(.primary)
            }
        }
        var result = styled.first ?? Text("")
        for next in styled.dropFirst() {
            result = Text("\(result)/\(next)")
        }
        return guess ? Text("probably \(result)") : result
    }

    /// The headword as plain text, e.g. "het huis · huizen · huisje" or "probably de".
    static func articleAccessibilityLabel(_ insight: WordInsight) -> String {
        let articles = insight.articles.map(\.rawValue).joined(separator: "/")
        let prefix = insight.articleIsGuess ? "probably \(articles)" : articles
        let parts = insight.nounParts
        return parts.isEmpty ? prefix : "\(prefix) \(parts.joined(separator: " · "))"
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
            keyPhraseList(content.sentenceKeyPhrases)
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
