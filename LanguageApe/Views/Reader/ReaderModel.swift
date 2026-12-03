import Foundation
import Observation
import SwiftData

/// The reader's behavior, without any SwiftUI: which page is shown, what's selected, the
/// translation popover's state, saved-word highlights, and saving. `ReaderView` forwards
/// gestures here and renders the result, so this is what the unit tests exercise.
@Observable
final class ReaderModel {
    let story: Story
    @ObservationIgnored let translator: any Translator
    /// Word frames reported by the view, in the reader's coordinate space. Not observed.
    @ObservationIgnored let frames = FrameStore()

    var pageIndex = 0
    private(set) var page: ReaderPage?
    private(set) var selection: SelectionModel?
    private(set) var card: TranslationCardContent?
    /// Token indices of saved words and phrases on the current page.
    private(set) var highlighted: Set<Int> = []
    /// Tokens highlighted together with the selection: both parts of a separable verb ("bel … op")
    /// or an idiom's words, in those readings. Cleared whenever the card changes selection or closes.
    private(set) var linkedTokens: Set<Int> = []
    var showInstallSheet = false
    /// Paragraph at the top of the screen, bound to the scroll view's position. Nil means the top
    /// of the page. Saved to the story as the reader scrolls, and restored when it reopens.
    var topParagraph: Int? {
        didSet { if topParagraph != oldValue { saveParagraphPosition() } }
    }

    @ObservationIgnored private var savedTerms: [SavedTerm] = []
    /// The page index the current `page` was built for; nil before the first build.
    @ObservationIgnored private var builtPageIndex: Int?
    @ObservationIgnored private(set) var translationTask: Task<Void, Never>?

    init(story: Story, translator: any Translator) {
        self.story = story
        self.translator = translator
        self.pageIndex = story.resumePageIndex
    }

    var pages: [StoryPage] { story.sortedPages }

    var currentPage: StoryPage? {
        pages.indices.contains(pageIndex) ? pages[pageIndex] : nil
    }

    var canGoBack: Bool { pageIndex > 0 }
    var canGoForward: Bool { pageIndex < pages.count - 1 }

    func goBack() { if canGoBack { pageIndex -= 1 } }
    func goForward() { if canGoForward { pageIndex += 1 } }

    func didAppear() { story.lastOpenedAt = .now }

    /// Jump to a newly added page.
    func pageCountChanged(from old: Int, to new: Int) {
        if new > old { pageIndex = new - 1 }
    }

    /// Union of the selected words' frames, for anchoring the popover.
    var selectionRect: CGRect? {
        guard let range = selection?.selection else { return nil }
        return range.compactMap { frames.frames[$0] }.reduce(nil) { $0?.union($1) ?? $1 }
    }

    // MARK: - Page

    /// Rebuild the current page's tokens. Call when the page index or its text changes.
    func rebuildPage() {
        if !pages.isEmpty, !pages.indices.contains(pageIndex) {
            pageIndex = pages.count - 1
        }
        translationTask?.cancel()
        card = nil
        linkedTokens = []
        frames.reset(for: nil)
        if let currentPage {
            let paragraphs = PageCleaner.clean(currentPage.paragraphs, title: story.title)
            let newPage = ReaderPage(paragraphs: paragraphs)
            frames.reset(for: newPage.id)
            page = newPage
            selection = SelectionModel(page: newPage)
        } else {
            page = nil
            selection = nil
        }
        recomputeHighlights()
        updateReadingPosition()
    }

    /// The saved words changed. Each term also highlights its other
    /// forms (see `Lemmatizer`).
    func updateSavedTerms(_ terms: [SavedTerm]) {
        savedTerms = terms
        recomputeHighlights()
    }

    private func recomputeHighlights() {
        highlighted = page?.tokenIndices(matching: savedTerms) ?? []
    }

    // MARK: - Reading position

    /// After a rebuild: restore the saved paragraph on the first build, start a newly shown page at
    /// the top, and keep the position (clamped) when only the page's text changed.
    private func updateReadingPosition() {
        let paragraphCount = page?.paragraphs.count ?? 0
        if builtPageIndex == nil, currentPage != nil {
            let saved = story.lastParagraphIndex
            topParagraph = saved > 0 && saved < paragraphCount ? saved : nil
        } else if builtPageIndex != pageIndex {
            topParagraph = nil
        } else if let top = topParagraph, top >= paragraphCount {
            topParagraph = paragraphCount > 0 ? paragraphCount - 1 : nil
        }
        builtPageIndex = currentPage == nil ? nil : pageIndex
        if currentPage != nil, story.lastPageIndex != pageIndex {
            story.lastPageIndex = pageIndex
            saveParagraphPosition()
        }
    }

    private func saveParagraphPosition() {
        guard builtPageIndex != nil || currentPage != nil else { return }
        let paragraph = topParagraph ?? 0
        if story.lastParagraphIndex != paragraph { story.lastParagraphIndex = paragraph }
    }

    // MARK: - Keyboard and VoiceOver selection

    /// Move the selection to the word `offset` words away and translate it (⌥← / ⌥→ on Mac, and
    /// VoiceOver's adjustable action within a paragraph). `scope` limits the words to step through
    /// (a paragraph); by default it's the whole page. With nothing selected in the scope, moving
    /// forward selects its first word and moving back its last.
    func moveSelection(by offset: Int, within scope: [Int]? = nil) {
        guard let page, offset != 0 else { return }
        let words = (scope ?? page.wordIndices).filter { page.tokens.indices.contains($0) && page.tokens[$0].isWord }
        guard let firstWord = words.first, let lastWord = words.last else { return }
        let target: Int
        if let range = selection?.selection, range.lowerBound >= firstWord, range.upperBound <= lastWord {
            let anchor = offset > 0 ? range.upperBound : range.lowerBound
            let position = offset > 0
                ? (words.lastIndex { $0 <= anchor } ?? -1) + offset
                : (words.firstIndex { $0 >= anchor } ?? words.count) + offset
            target = words[min(max(position, 0), words.count - 1)]
        } else {
            target = offset > 0 ? firstWord : lastWord
        }
        selectTokens(target...target)
    }

    /// Select a token range directly (VoiceOver actions, keyboard) and translate it.
    /// The range is trimmed to start and end on words; a range with no words is ignored.
    func selectTokens(_ range: ClosedRange<Int>) {
        guard var model = selection, model.select(range) else { return }
        translationTask?.cancel()
        selection = model
        translateSelection()
    }

    // MARK: - Gestures

    func tap(at location: CGPoint) {
        guard var model = selection else { return }
        if model.tap(at: location, frames: frames.frames) {
            // A tap inside a highlighted study-list phrase selects the whole phrase.
            if let index = model.selection?.lowerBound,
               let run = Self.highlightedRun(around: index, highlighted: highlighted), run.count > 1 {
                model.select(run)
            }
            selection = model
            translateSelection()
        } else {
            closeCard()
        }
    }

    /// The contiguous run of highlighted tokens containing `index` (a saved phrase's words and the
    /// spaces between them), or nil when `index` isn't highlighted.
    nonisolated static func highlightedRun(around index: Int, highlighted: Set<Int>) -> ClosedRange<Int>? {
        guard highlighted.contains(index) else { return nil }
        var lower = index, upper = index
        while highlighted.contains(lower - 1) { lower -= 1 }
        while highlighted.contains(upper + 1) { upper += 1 }
        return lower...upper
    }

    func dragChanged(start: CGPoint, location: CGPoint) {
        guard var model = selection else { return }
        if !model.isDragging {
            translationTask?.cancel()
            linkedTokens = []
            model.beginDrag(at: start, frames: frames.frames)
        }
        model.updateDrag(to: location, frames: frames.frames)
        selection = model
        if let text = model.selectedText {
            card = TranslationCardContent(source: text, context: model.context ?? "", phase: .selecting)
        }
    }

    // MARK: - Reveal
    // With `PopoverRevealMode.hidden`, a new selection's popover shows only the study-list star and a
    // book button; the translation is still fetched in the background, so revealing is instant.

    /// Set by the view from the user's setting. `.immediate` keeps the popover fully shown.
    @ObservationIgnored var revealMode: PopoverRevealMode = .immediate
    /// Whether the current selection's popover has been revealed. Readings and retries keep it.
    @ObservationIgnored private var isRevealed = true
    /// Where to save once the translation arrives, after the star was tapped too early.
    @ObservationIgnored private var pendingSaveContext: ModelContext?

    /// The book button: show the translation and details.
    func revealTranslation() {
        isRevealed = true
        card?.isRevealed = true
    }

    /// The star: add to or remove from the study list. Before the translation has arrived, a new
    /// word is saved as soon as it does (never with an empty translation).
    func saveTapped(in modelContext: ModelContext) {
        guard let content = card, content.phase != .selecting else { return }
        let key = SavedWord.makeKey(term: content.source)
        let alreadySaved = ((try? modelContext.fetchCount(
            FetchDescriptor<SavedWord>(predicate: #Predicate { $0.key == key }))) ?? 0) > 0
        if content.translation != nil || alreadySaved {
            pendingSaveContext = nil
            card?.savePending = false
            toggleSave(content, in: modelContext)
        } else if case .loading = content.phase {
            pendingSaveContext = modelContext
            card?.savePending = true
        }
    }

    /// Save the word the star was tapped for, now that its translation has arrived.
    private func completePendingSave() {
        guard let context = pendingSaveContext, let content = card, content.translation != nil else { return }
        pendingSaveContext = nil
        card?.savePending = false
        toggleSave(content, in: context)
    }

    private func cancelPendingSave() {
        pendingSaveContext = nil
        card?.savePending = false
    }

    func dragEnded() {
        guard var model = selection, model.isDragging else { return }
        model.endDrag()
        selection = model
        translateSelection()
    }

    func closeCard() {
        pendingSaveContext = nil
        translationTask?.cancel()
        card = nil
        linkedTokens = []
        selection?.clear()
    }

    // MARK: - Translation

    /// Translate the current selection. Tests can await `translationTask` for the result.
    /// A confidently detected split separable verb is applied straight away (see `WordInsight.reading`).
    func translateSelection() {
        guard let model = selection, let text = model.selectedText else { return }
        // Never translate a selection of only spaces or punctuation.
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else {
            closeCard()
            return
        }
        // A new selection starts hidden or revealed per the setting.
        isRevealed = revealMode == .immediate
        pendingSaveContext = nil
        let insight = model.selection.flatMap { insightBuilder.insight(for: $0, in: model.page) }
        present(text: text, context: model.context ?? "", insight: insight)
    }

    /// Show the card for the insight's current reading: the tapped word, the separable verb's
    /// infinitive, or the idiom with its dictionary meaning. Without an insight, plain `text`.
    private func present(text: String, context: String, insight: WordInsight?) {
        linkedTokens = insight?.linkedTokens ?? []
        switch insight?.reading {
        case .separable?:
            if let lemma = insight?.separable?.entry.lemma {
                startTranslation(of: lemma, context: context, insight: insight)
            }
        case .idiom?:
            if let idiom = insight?.idiom?.idiom {
                // The idiom's meaning comes from the dictionary; no translation needed.
                translationTask?.cancel()
                translationTask = nil
                var content = TranslationCardContent(source: idiom.phrase, context: context,
                                                     phase: .translated(idiom.gloss))
                content.insight = insight
                content.isRevealed = isRevealed
                card = content
                completePendingSave()
            }
        case .word?, nil:
            startTranslation(of: text, context: context, insight: insight)
        }
    }

    /// Show the card for `text` and translate it (from the cache when possible).
    private func startTranslation(of text: String, context: String, insight: WordInsight?) {
        translationTask?.cancel()
        translationTask = nil

        var content = TranslationCardContent(source: text, context: context, phase: .loading)
        content.insight = insight
        content.isRevealed = isRevealed
        // A save requested for another text (e.g. before switching readings) doesn't carry over.
        if card?.source != text { pendingSaveContext = nil }
        content.savePending = pendingSaveContext != nil
        if let cached = translator.cachedTranslation(of: text) {
            content.phase = .translated(cached)
            card = content
            completePendingSave()
            return
        }
        card = content
        translationTask = Task {
            let result = await translator.translate(text)
            guard !Task.isCancelled, card?.source == text else { return }
            switch result {
            case .success(let translation):
                card?.phase = .translated(translation)
                completePendingSave()
            case .failure(.notInstalled):
                cancelPendingSave()
                card?.phase = .failed("\(Dutch.displayName) isn't downloaded.")
                showInstallSheet = true
            case .failure(.other(let message)):
                cancelPendingSave()
                card?.phase = .failed(message)
            }
        }
    }

    /// Whether Edit Line can start: something is selected and its popover is showing.
    var canEditLine: Bool { card != nil && selection?.selection != nil && card?.phase != .selecting }

    /// The … menu's Edit Line: open a text field holding the selected text, to fix it on the page
    /// (an OCR error, a missing word).
    func beginEditingLine() {
        guard canEditLine, let text = selection?.selectedText else { return }
        card?.editingText = text
        card?.isEditing = true
    }

    /// Close Edit Line without changing anything.
    func cancelEditingLine() {
        card?.isEditing = false
    }

    /// Edit Line's Done: replace the selected text on the page with `text`, then clear the selection.
    func replaceSelection(with text: String) {
        let replacement = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let page, let range = selection?.selection, let currentPage else { return cancelEditingLine() }
        guard replacement != page.text(for: range),
              let newText = PageTextEdit.replacing(page.sourceRange(range), in: page.text, with: replacement,
                                                   storedText: currentPage.text)
        else { return cancelEditingLine() }
        story.updateText(of: currentPage, to: newText)
        rebuildPage()
    }

    /// The popover's Retry: translate the card's text again, in the same reading.
    func retryTranslation() {
        if let card, let insight = card.insight {
            present(text: insight.word, context: card.context, insight: insight)
        } else {
            translateSelection()
        }
    }

    // MARK: - Word insight
    // The lexicon's view of the selected word: de/het, forms, separable verbs, compounds.

    /// Builds the popover's grammar insight. Tests inject one with an `InMemoryLexicon`.
    @ObservationIgnored var insightBuilder = WordInsightBuilder()

    /// Switch the popover to another reading of the same selection, in place: the tapped word, the
    /// separable verb it's part of, or the idiom around it. Readings that don't apply are ignored.
    func setReading(_ reading: WordInsight.Reading) {
        guard let content = card, var insight = content.insight, insight.reading != reading else { return }
        switch reading {
        case .separable: guard insight.offersSeparable else { return }
        case .idiom: guard insight.idiom != nil else { return }
        case .word: break
        }
        insight.reading = reading
        present(text: insight.word, context: content.context, insight: insight)
    }

    /// Accept the "bel … op → opbellen?" suggestion: highlight both parts, and translate and save
    /// the separable verb's infinitive instead of the tapped word.
    func acceptSeparableVerb() { setReading(.separable) }

    /// The separable toggle: "Showing opbellen · Show belt only" ↔ "Show as opbellen".
    func toggleSeparableReading() {
        setReading(card?.insight?.reading == .separable ? .word : .separable)
    }

    /// The idiom line: switch to the idiom, or back to the tapped word.
    func toggleIdiomReading() {
        setReading(card?.insight?.reading == .idiom ? .word : .idiom)
    }

    // MARK: - Saving

    func isSaved(_ content: TranslationCardContent, savedKeys: Set<String>) -> Bool {
        savedKeys.contains(SavedWord.makeKey(term: content.source))
    }

    /// Save the popover's text and translation, or remove it if it's already saved.
    func toggleSave(_ content: TranslationCardContent, in modelContext: ModelContext) {
        let key = SavedWord.makeKey(term: content.source)
        let descriptor = FetchDescriptor<SavedWord>(predicate: #Predicate { $0.key == key })
        if let existing = try? modelContext.fetch(descriptor).first {
            modelContext.delete(existing)
        } else if let translation = content.translation {
            SavedWord.upsert(term: content.source, translation: translation,
                             context: content.context, storyID: story.id,
                             pageIndex: pageIndex, paragraphIndex: selectedParagraph, in: modelContext)
        }
    }

    /// The reader paragraph holding the start of the selection, recorded with a saved word so the
    /// Study List can link back to it.
    var selectedParagraph: Int? {
        guard let start = selection?.selection?.lowerBound else { return nil }
        return page?.paragraphs.firstIndex { $0.contains(start) }
    }

    // MARK: - Sentence translation
    // Owned by the popover actions: translating the whole context sentence, and speaking.

    /// Speaks the selection or sentence. Tests replace it with a fake.
    @ObservationIgnored var speaker: any Speaker = SpeechService.shared
    /// The running sentence translation. Tests can await it.
    @ObservationIgnored private(set) var sentenceTask: Task<Void, Never>?

    /// Translate the popover's context sentence and show it under the word translation.
    func translateSentence() {
        guard let content = card, content.canTranslateSentence else { return }
        sentenceTask?.cancel()
        sentenceTask = nil
        let sentence = content.context
        let source = content.source
        if let model = selection, let index = model.selection?.lowerBound {
            card?.sentenceKeyPhrases = insightBuilder.sentenceKeyPhrases(around: index, in: model.page)
        }

        if let cached = translator.cachedTranslation(of: sentence) {
            card?.sentence = .translated(cached)
            return
        }
        card?.sentence = .loading
        sentenceTask = Task {
            let result = await translator.translate(sentence)
            // Ignore the result if the selection changed meanwhile.
            guard !Task.isCancelled, card?.source == source, card?.context == sentence else { return }
            switch result {
            case .success(let translation):
                card?.sentence = .translated(translation)
            case .failure(.notInstalled):
                card?.sentence = .failed("\(Dutch.displayName) isn't downloaded.")
                showInstallSheet = true
            case .failure(.other(let message)):
                card?.sentence = .failed(message)
            }
        }
    }

    /// The sentence button: translate the sentence, or hide its translation if it's showing.
    func toggleSentenceTranslation() {
        if card?.sentenceTranslation != nil {
            sentenceTask?.cancel()
            card?.sentence = nil
        } else {
            translateSentence()
        }
    }

    /// Speak the selected word or phrase.
    func speakSelection() {
        guard let text = card?.source ?? selection?.selectedText else { return }
        speaker.speak(text)
    }

    /// Speak the whole sentence around the selection.
    func speakSentence() {
        guard let sentence = card?.context, !sentence.isEmpty else { return }
        speaker.speak(sentence)
    }

    func stopSpeaking() {
        speaker.stop()
    }
}
