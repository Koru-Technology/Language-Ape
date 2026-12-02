import SwiftData
import SwiftUI

/// Paged reader with tap / drag-to-select translation, saving words, and "Add page" (`CaptureMenu(appendingTo:)`).
/// Behavior lives in `ReaderModel`; this view lays out the page, forwards gestures and renders state.
struct ReaderView: View {
    /// Named coordinate space shared by token frames and gesture locations.
    nonisolated static let coordinateSpace = "readerPage"
    static let defaultFontSize: Double = 22

    @Environment(\.modelContext) private var modelContext
    @Query private var savedWords: [SavedWord]
    @AppStorage("readerFontSize") private var fontSize: Double = ReaderView.defaultFontSize

    @State private var model: ReaderModel
    @State private var showOriginal = false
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
    }

    private var story: Story { model.story }
    private var pages: [StoryPage] { model.pages }
    private var currentPage: StoryPage? { model.currentPage }

    private var font: Font { .system(size: fontSize, design: .serif) }

    private var savedKeys: Set<String> { Set(savedWords.map(\.key)) }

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
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .navigationTitle(story.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { toolbarContent }
        .onAppear { model.didAppear() }
        .onChange(of: pageKey, initial: true) { model.rebuildPage() }
        .onChange(of: savedWords.map(\.savedTerm), initial: true) { _, terms in model.updateSavedTerms(terms) }
        .onChange(of: pages.count) { old, new in model.pageCountChanged(from: old, to: new) }
        .onChange(of: fontSize) { model.closeCard() }
        .onChange(of: model.card?.translation) { _, translation in
            // VoiceOver users don't see the popover appear; read the translation out.
            if voiceOverEnabled, let translation {
                AccessibilityNotification.Announcement(translation).post()
            }
        }
        .onDisappear { model.closeCard() }
        #if os(macOS)
        .onExitCommand { model.closeCard() }
        #endif
        .sheet(isPresented: $model.showInstallSheet) {
            InstallDutchSheet()
        }
        .sheet(isPresented: $showOriginal) { originalPhotoSheet }
    }

    // MARK: - Page content and gestures

    @ViewBuilder
    private var readerContent: some View {
        if let page = model.page {
            ScrollViewReader { proxy in
                ScrollView {
                    pageContent(page)
                        .frame(maxWidth: 720)
                        .frame(maxWidth: .infinity)
                }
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
                                   onToggleSave: { model.toggleSave(card, in: modelContext) },
                                   onRetry: model.retryTranslation,
                                   onSpeak: model.speakSelection,
                                   onSpeakSentence: model.speakSentence,
                                   onToggleSentence: model.toggleSentenceTranslation,
                                   onStopSpeaking: model.stopSpeaking,
                                   onAcceptSeparable: model.acceptSeparableVerb,
                                   onToggleSeparable: model.toggleSeparableReading,
                                   onToggleIdiom: model.toggleIdiomReading)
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
                                             source: model.card?.source, translation: model.card?.translation),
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

    /// ⌥← / ⌥→ select the previous / next word (Mac, and iPad with a keyboard).
    private var keyboardCommands: some View {
        ZStack {
            Button("Previous Word") { model.moveSelection(by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: .option)
            Button("Next Word") { model.moveSelection(by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: .option)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
        .disabled(model.page == nil)
    }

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

    @ViewBuilder
    private var bottomBar: some View {
        if pages.count > 1 {
            pageNavigation
                .padding(.vertical, 8)
                .background(.bar)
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

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if currentPage?.imageData != nil {
                Button(action: showOriginalPhoto) {
                    Label("Original Photo", systemImage: showsPhotoSidePanel ? "photo.fill" : "photo")
                }
                .accessibilityValue(showsPhotoSidePanel ? "Shown" : "")
            }
            Menu {
                Button("Larger Text", systemImage: "textformat.size.larger") {
                    fontSize = min(fontSize + 2, 40)
                }
                .keyboardShortcut("+")
                Button("Smaller Text", systemImage: "textformat.size.smaller") {
                    fontSize = max(fontSize - 2, 14)
                }
                .keyboardShortcut("-")
                Button("Default Size", systemImage: "arrow.counterclockwise") {
                    fontSize = Self.defaultFontSize
                }
                .keyboardShortcut("0")
            } label: {
                Label("Text Size", systemImage: "textformat.size")
            }
            CaptureMenu(appendingTo: story)
            EditPagesButton(story: story)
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
