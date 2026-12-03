import SwiftData
import SwiftUI

/// Paged reader with tap / drag-to-select translation, saving words, and a single options menu
/// (original photo, appearance, add page, edit pages).
/// Behavior lives in `ReaderModel`; this view lays out the page, forwards gestures and renders state.
struct ReaderView: View {
    /// Named coordinate space shared by token frames and gesture locations.
    nonisolated static let coordinateSpace = "readerPage"
    static let defaultFontSize: Double = 22

    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Query private var savedWords: [SavedWord]
    @AppStorage(ReaderAppearance.Key.fontSize) private var fontSize: Double = ReaderView.defaultFontSize
    @AppStorage(ReaderAppearance.Key.theme) private var globalTheme = ReaderAppearance.defaultTheme.rawValue
    @AppStorage(ReaderAppearance.Key.font) private var globalFont = ReaderAppearance.defaultFont.rawValue
    @AppStorage(PopoverRevealMode.key) private var revealMode = PopoverRevealMode.default.rawValue
    @AppStorage(KnownWords.thresholdKey) private var knownThreshold = KnownWords.defaultThreshold

    @State private var model: ReaderModel
    @State private var showOriginal = false
    /// Add Page's import flow; its pickers and sheets attach to the reader, not to the options menu.
    @State private var addPage: CaptureController
    @State private var showPageEditor = false
    /// On wide layouts, the original photo shows in a panel beside the text instead of a sheet.
    @AppStorage("readerShowsPhotoPanel") private var showsPhotoPanel = false
    /// Top of the visible scroll area, in the page's coordinate space (for tooltip placement).
    @State private var visibleTop: CGFloat = 0

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @AppStorage(ReaderAccessibility.paragraphModeKey) private var forceParagraphAccessibility = false
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    private static let pagePadding: CGFloat = 24

    init(story: Story, translator: any Translator) {
        _savedWords = Query(filter: #Predicate<SavedWord> { $0.languageCode == "nl" })
        _model = State(initialValue: ReaderModel(story: story, translator: translator))
        _addPage = State(initialValue: CaptureController(appendingTo: story))
    }

    private var story: Story { model.story }
    private var pages: [StoryPage] { model.pages }
    private var currentPage: StoryPage? { model.currentPage }

    /// This story's theme and font, or the global ones.
    private var appearance: ReaderAppearance {
        ReaderAppearance.resolve(globalTheme: globalTheme, globalFont: globalFont,
                                 storyTheme: story.themeOverride, storyFont: story.fontOverride)
    }

    private var font: Font { appearance.font.font(size: fontSize) }

    private var savedKeys: Set<String> { Set(savedWords.map(\.key)) }

    /// The study-list words still being learned: the ones the page highlights. Known words read as
    /// plain text and count as understood in Comprehension (the star still shows them as saved).
    private var learningTerms: [SavedTerm] {
        savedWords.filter { !$0.isKnown(thresholdDays: knownThreshold) }.map(\.savedTerm)
    }

    var body: some View {
        HStack(spacing: 0) {
            readerContent
            if showsPhotoSidePanel, let data = currentPage?.imageData {
                Divider()
                PagePhotoView(imageData: data, pageNumber: model.pageIndex + 1)
                    .containerRelativeFrame(.horizontal) { width, _ in width * 0.42 }
                    .background(.background.secondary)
                    .accessibilityIdentifier("originalPhotoPanel")
            }
        }
        .background { keyboardCommands }
        .background(appearance.theme.pageBackground)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .navigationTitle(story.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { toolbarContent }
        .onAppear {
            model.didAppear()
            appState.activeReaderTheme = appearance.theme
        }
        .onChange(of: appearance.theme) { _, theme in appState.activeReaderTheme = theme }
        .onChange(of: pageKey, initial: true) { model.rebuildPage() }
        .onChange(of: learningTerms, initial: true) { _, terms in model.updateSavedTerms(terms) }
        .onChange(of: pages.count) { old, new in model.pageCountChanged(from: old, to: new) }
        .onChange(of: fontSize) { model.closeCard() }
        .onChange(of: revealMode, initial: true) { _, mode in
            model.revealMode = PopoverRevealMode(rawValue: mode) ?? .default
        }
        .onChange(of: appearance) { model.closeCard() }
        .onChange(of: model.card?.translation) { _, translation in
            // VoiceOver users don't see the popover appear; read the translation out.
            if voiceOverEnabled, let translation, model.card?.isRevealed == true {
                AccessibilityNotification.Announcement(translation).post()
            }
        }
        .onChange(of: model.card?.isRevealed) { _, revealed in
            if voiceOverEnabled, revealed == true, let translation = model.card?.translation {
                AccessibilityNotification.Announcement(translation).post()
            }
        }
        .onDisappear {
            model.closeCard()
            if appState.activeReaderTheme == appearance.theme { appState.activeReaderTheme = nil }
        }
        #if os(macOS)
        .onExitCommand { model.closeCard() }
        #endif
        .sheet(isPresented: $model.showInstallSheet) {
            InstallDutchSheet()
        }
        .sheet(isPresented: $showOriginal) { originalPhotoSheet }
        .sheet(isPresented: $showPageEditor) { PageEditorView(story: story) }
        .captureImporter(addPage)
    }

    // MARK: - Page content and gestures

    @ViewBuilder
    private var readerContent: some View {
        if let page = model.page {
            ScrollViewReader { proxy in
                ScrollView {
                    pageContent(page)
                        // New views for each tokenization, so every word reports a fresh frame.
                        .id(page.id)
                        .frame(maxWidth: 720)
                        .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("readerPage")
                .accessibilityValue("\(appearance.theme.displayName), \(appearance.font.displayName)")
                // Reports the paragraph at the top as the user scrolls (saved as the reading position).
                .scrollPosition(id: $model.topParagraph, anchor: .top)
                .scrollDisabled(model.selection?.isDragging == true)
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, top in
                    visibleTop = top
                }
                // A scroll view ignores the position's initial value, so restore it explicitly.
                .onAppear {
                    if let paragraph = model.topParagraph { proxy.scrollTo(paragraph, anchor: .top) }
                }
            }
            // A new scroll view per page, so another page starts at the top.
            .id(model.pageIndex)
        } else if pages.isEmpty {
            ContentUnavailableView("No Pages Yet", systemImage: "doc.text",
                                   description: Text("Add a page to start reading."))
        } else {
            ProgressView()
        }
    }

    private func pageContent(_ page: ReaderPage) -> some View {
        // The clear spacer makes the page at least as tall as the visible area, so taps below a
        // short page land on it and close the popover. Padding is inside the tappable area and the
        // coordinate space too, so taps in the margins reach the tap handler.
        ZStack(alignment: .topLeading) {
            Color.clear.containerRelativeFrame(.vertical)
            paragraphs(page)
                .padding(.horizontal, 20)
                .padding(.vertical, Self.pagePadding)
        }
        .contentShape(Rectangle())
        .coordinateSpace(.named(Self.coordinateSpace))
        .onTapGesture(coordinateSpace: .named(Self.coordinateSpace)) { location in
            model.tap(at: location)
        }
        #if os(iOS)
        .gesture(
            LongPressDragRecognizer(coordinateSpace: .named(Self.coordinateSpace),
                                    onChanged: model.dragChanged(start:location:),
                                    onEnded: model.dragEnded)
        )
        #else
        .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.coordinateSpace))
                .onChanged { model.dragChanged(start: $0.startLocation, location: $0.location) }
                .onEnded { _ in model.dragEnded() }
        )
        #endif
        // Outside the gestures, so taps on the popover don't reach the page's tap handler.
        .overlay(alignment: .topLeading) { popover }
    }

    private func paragraphs(_ page: ReaderPage) -> some View {
        VStack(alignment: .leading, spacing: fontSize * 0.9) {
            ForEach(page.paragraphs.indices, id: \.self) { index in
                ParagraphView(page: page,
                              tokenIndices: page.paragraphs[index],
                              selection: model.selection?.selection,
                              linked: model.linkedTokens,
                              underlined: model.highlighted,
                              font: font,
                              textColor: appearance.theme.textColor,
                              lineSpacing: fontSize * 0.45,
                              frames: model.frames,
                              accessibility: paragraphAccessibility(page, paragraph: index))
                    .id(index)
            }
        }
        .scrollTargetLayout()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var popover: some View {
        if let card = model.card, let anchor = model.selectionRect {
            TooltipPlacement(anchor: anchor, visibleTop: visibleTop) {
                TranslationPopover(content: card,
                                   isSaved: model.isSaved(card, savedKeys: savedKeys),
                                   onToggleSave: { model.saveTapped(in: modelContext) },
                                   onRetry: model.retryTranslation,
                                   onSpeak: model.speakSelection,
                                   onSpeakSentence: model.speakSentence,
                                   onToggleSentence: model.toggleSentenceTranslation,
                                   onStopSpeaking: model.stopSpeaking,
                                   onAcceptSeparable: model.acceptSeparableVerb,
                                   onToggleSeparable: model.toggleSeparableReading,
                                   onToggleIdiom: model.toggleIdiomReading,
                                   onReveal: model.revealTranslation,
                                   onEdit: model.replaceSelection(with:),
                                   onCancelEdit: model.cancelEditingLine)
            }
            .transition(.opacity)
        }
    }

    // MARK: - Accessibility and keyboard

    private var usesParagraphAccessibility: Bool { voiceOverEnabled || forceParagraphAccessibility }

    private func paragraphAccessibility(_ page: ReaderPage, paragraph index: Int) -> ParagraphAccessibility? {
        guard usesParagraphAccessibility else { return nil }
        let tokens = page.paragraphs[index]
        let words = tokens.filter { page.tokens[$0].isWord }
        let selection = model.selection?.selection
        return ParagraphAccessibility(
            value: ReaderAccessibility.value(selection: selection, tokenIndices: tokens,
                                             source: model.card?.source,
                                             translation: model.card?.isRevealed == true ? model.card?.translation : nil),
            step: { model.moveSelection(by: $0, within: words) },
            translateSentence: {
                let sentences = ReaderAccessibility.sentences(of: page, tokenIndices: tokens)
                let current = selection.flatMap { range in words.contains(range.lowerBound) ? range : nil }
                if let sentence = ReaderAccessibility.sentence(containing: current, in: sentences) {
                    model.selectTokens(sentence)
                }
            },
            translateParagraph: {
                if let first = words.first, let last = words.last { model.selectTokens(first...last) }
            })
    }

    /// Hidden keyboard shortcuts (Mac, and iPad with a keyboard): ⌥← / ⌥→ select the previous / next
    /// word; ⌘+ / ⌘− / ⌘0 change the text size, which lives in the options menu.
    private var keyboardCommands: some View {
        ZStack {
            Button("Previous Word") { model.moveSelection(by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: .option)
                .disabled(model.page == nil)
            Button("Next Word") { model.moveSelection(by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: .option)
                .disabled(model.page == nil)
            Button("Larger Text", action: largerText).keyboardShortcut("+")
            Button("Larger Text", action: largerText).keyboardShortcut("=")
            Button("Smaller Text", action: smallerText).keyboardShortcut("-")
            Button("Default Text Size", action: defaultTextSize).keyboardShortcut("0")
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private func largerText() { fontSize = min(fontSize + 2, 40) }
    private func smallerText() { fontSize = max(fontSize - 2, 14) }
    private func defaultTextSize() { fontSize = Self.defaultFontSize }

    // MARK: - Photo

    private var isWideLayout: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    private var showsPhotoSidePanel: Bool {
        ReaderLayout.showsPhotoPanel(isWide: isWideLayout, hasPhoto: currentPage?.imageData != nil,
                                     panelEnabled: showsPhotoPanel)
    }

    private func showOriginalPhoto() {
        if isWideLayout {
            withAnimation(.snappy) { showsPhotoPanel.toggle() }
        } else {
            showOriginal = true
        }
    }

    // MARK: - Page state

    private struct PageKey: Equatable {
        var index: Int
        var text: String
    }

    private var pageKey: PageKey {
        PageKey(index: model.pageIndex, text: currentPage?.text ?? "")
    }

    // MARK: - Chrome

    /// The comprehension bar on every page, and page navigation for stories with several pages.
    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: 0) {
            if let comprehension = model.comprehension {
                ComprehensionBar(fraction: comprehension, theme: appearance.theme)
            }
            if pages.count > 1 {
                pageNavigation
                    .padding(.vertical, 8)
                    .background(.bar)
            }
        }
    }

    private var pageNavigation: some View {
        HStack {
            Button { model.goBack() } label: {
                Label("Previous Page", systemImage: "chevron.left")
            }
            .disabled(!model.canGoBack)
            .keyboardShortcut(.leftArrow, modifiers: [])

            Spacer()
            Text("Page \(model.pageIndex + 1) of \(pages.count)")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer()

            Button { model.goForward() } label: {
                Label("Next Page", systemImage: "chevron.right")
            }
            .disabled(!model.canGoForward)
            .keyboardShortcut(.rightArrow, modifiers: [])
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .padding(.horizontal)
    }

    /// Everything else lives behind one gear menu, so the reader's toolbar stays quiet.
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                if currentPage?.imageData != nil {
                    Button(action: showOriginalPhoto) {
                        Label(showsPhotoSidePanel ? "Hide Original Photo" : "Original Photo",
                              systemImage: showsPhotoSidePanel ? "photo.fill" : "photo")
                    }
                }
                Menu {
                    StoryAppearanceMenu(story: story)
                    Divider()
                    Button("Larger Text", systemImage: "textformat.size.larger", action: largerText)
                    Button("Smaller Text", systemImage: "textformat.size.smaller", action: smallerText)
                    Button("Default Size", systemImage: "arrow.counterclockwise", action: defaultTextSize)
                } label: {
                    Label("Appearance", systemImage: "textformat.size")
                }
                Menu {
                    CaptureMenuItems(controller: addPage)
                } label: {
                    Label("Add Page", systemImage: "plus")
                }
                .disabled(addPage.isLoading)
                Button { showPageEditor = true } label: {
                    Label("Edit Pages", systemImage: "doc.text.magnifyingglass")
                }
                .disabled(story.pageCount == 0)
                // Edit the selected word or phrase in the popover (what's translated and saved).
                Button(action: model.beginEditingLine) {
                    Label("Edit Line", systemImage: "pencil")
                }
                .disabled(!model.canEditLine)
            } label: {
                if addPage.isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Reader Options", systemImage: "ellipsis")
                }
            }
            .accessibilityIdentifier("readerOptions")
        }
    }

    private var originalPhotoSheet: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Page \(model.pageIndex + 1)").font(.headline)
                Spacer()
                Button("Done") { showOriginal = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            if let data = currentPage?.imageData {
                PagePhotoView(imageData: data, pageNumber: model.pageIndex + 1)
            }
        }
        .frame(minWidth: 400, minHeight: 500)
    }
}
