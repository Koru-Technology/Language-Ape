import SwiftData
import SwiftUI

/// Paged reader with tap / drag-to-select translation, saving words, and "Add page" (`CaptureMenu(appendingTo:)`).
struct ReaderView: View {
    let story: Story

    /// Named coordinate space shared by token frames and gesture locations.
    nonisolated static let coordinateSpace = "readerPage"
    static let defaultFontSize: Double = 22

    @Environment(\.modelContext) private var modelContext
    @Query private var savedWords: [SavedWord]
    @AppStorage("readerFontSize") private var fontSize: Double = ReaderView.defaultFontSize

    @State private var pageIndex = 0
    @State private var page: ReaderPage?
    @State private var selection: SelectionModel?
    @State private var frames = FrameStore()
    @State private var underlined: Set<Int> = []
    @State private var card: TranslationCardContent?
    @State private var translationTask: Task<Void, Never>?
    @State private var translator: TranslationService
    @State private var showInstallSheet = false
    @State private var showOriginal = false
    /// Top of the visible scroll area, in the page's coordinate space (for tooltip placement).
    @State private var visibleTop: CGFloat = 0

    private static let pagePadding: CGFloat = 24

    init(story: Story) {
        self.story = story
        let code = story.languageCode
        _savedWords = Query(filter: #Predicate<SavedWord> { $0.languageCode == code })
        _translator = State(initialValue: TranslationService(
            source: story.language, target: StudyLanguage.nativeLanguage))
    }

    private var pages: [StoryPage] { story.sortedPages }

    private var currentPage: StoryPage? {
        pages.indices.contains(pageIndex) ? pages[pageIndex] : nil
    }

    private var font: Font { .system(size: fontSize, design: .serif) }

    private var savedKeys: Set<String> { Set(savedWords.map(\.key)) }

    var body: some View {
        Group {
            if let page {
                ScrollView {
                    pageContent(page)
                        .padding(.horizontal, 20)
                        .padding(.vertical, Self.pagePadding)
                        .frame(maxWidth: 720)
                        .frame(maxWidth: .infinity)
                }
                .scrollDisabled(selection?.isDragging == true)
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, top in
                    visibleTop = top - Self.pagePadding
                }
            } else if pages.isEmpty {
                ContentUnavailableView("No Pages Yet", systemImage: "doc.text",
                                       description: Text("Add a page to start reading."))
            } else {
                ProgressView()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .navigationTitle(story.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { toolbarContent }
        .onAppear { story.lastOpenedAt = .now }
        .onChange(of: pageKey, initial: true) { rebuildPage() }
        .onChange(of: savedWords.map(\.term)) { recomputeUnderlines() }
        .onChange(of: pages.count) { old, new in
            // Jump to a newly added page.
            if new > old { pageIndex = new - 1 }
        }
        .onChange(of: fontSize) { closeCard() }
        .onDisappear { translationTask?.cancel() }
        #if os(macOS)
        .onExitCommand { closeCard() }
        #endif
        .sheet(isPresented: $showInstallSheet) {
            InstallLanguageSheet(language: story.language)
        }
        .sheet(isPresented: $showOriginal) { originalPhotoSheet }
    }

    // MARK: - Page content and gestures

    private func pageContent(_ page: ReaderPage) -> some View {
        VStack(alignment: .leading, spacing: fontSize * 0.9) {
            ForEach(page.paragraphs.indices, id: \.self) { index in
                ParagraphView(page: page,
                              tokenIndices: page.paragraphs[index],
                              selection: selection?.selection,
                              underlined: underlined,
                              font: font,
                              lineSpacing: fontSize * 0.45,
                              frames: frames)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .coordinateSpace(.named(Self.coordinateSpace))
        .onTapGesture(coordinateSpace: .named(Self.coordinateSpace)) { location in
            handleTap(at: location)
        }
        #if os(iOS)
        .gesture(
            LongPressDragRecognizer(coordinateSpace: .named(Self.coordinateSpace),
                                    onChanged: handleDragChanged(start:location:),
                                    onEnded: handleDragEnded)
        )
        #else
        .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.coordinateSpace))
                .onChanged { handleDragChanged(start: $0.startLocation, location: $0.location) }
                .onEnded { _ in handleDragEnded() }
        )
        #endif
        // Outside the gestures, so taps on the popover don't reach the page's tap handler.
        .overlay(alignment: .topLeading) { popover }
    }

    /// Union of the selected words' frames, in the page coordinate space.
    private var selectionRect: CGRect? {
        guard let range = selection?.selection else { return nil }
        return range.compactMap { frames.frames[$0] }.reduce(nil) { $0?.union($1) ?? $1 }
    }

    @ViewBuilder
    private var popover: some View {
        if let card, let anchor = selectionRect {
            TooltipPlacement(anchor: anchor, visibleTop: visibleTop) {
                TranslationPopover(content: card,
                                   isSaved: savedKeys.contains(SavedWord.makeKey(term: card.source, language: story.language)),
                                   onToggleSave: { toggleSave(card) },
                                   onRetry: translateSelection)
            }
            .transition(.opacity)
        }
    }

    private func handleTap(at location: CGPoint) {
        guard var model = selection else { return }
        if model.tap(at: location, frames: frames.frames) {
            selection = model
            translateSelection()
        } else {
            closeCard()
        }
    }

    private func handleDragChanged(start: CGPoint, location: CGPoint) {
        guard var model = selection else { return }
        if !model.isDragging {
            translationTask?.cancel()
            model.beginDrag(at: start, frames: frames.frames)
        }
        model.updateDrag(to: location, frames: frames.frames)
        selection = model
        if let text = model.selectedText {
            card = TranslationCardContent(source: text, context: model.context ?? "", phase: .selecting)
        }
    }

    private func handleDragEnded() {
        guard var model = selection, model.isDragging else { return }
        model.endDrag()
        selection = model
        translateSelection()
    }

    // MARK: - Translation

    private func translateSelection() {
        guard let model = selection, let text = model.selectedText else { return }
        translationTask?.cancel()

        if let cached = translator.cachedTranslation(of: text) {
            card = TranslationCardContent(source: text, context: model.context ?? "", phase: .translated(cached))
            return
        }
        card = TranslationCardContent(source: text, context: model.context ?? "", phase: .loading)
        translationTask = Task {
            let result = await translator.translate(text)
            guard !Task.isCancelled, card?.source == text else { return }
            switch result {
            case .success(let translation):
                card?.phase = .translated(translation)
            case .failure(.notInstalled):
                card?.phase = .failed("\(story.language.displayName) isn't downloaded.")
                showInstallSheet = true
            case .failure(.other(let message)):
                card?.phase = .failed(message)
            }
        }
    }

    private func closeCard() {
        translationTask?.cancel()
        card = nil
        selection?.clear()
    }

    private func toggleSave(_ content: TranslationCardContent) {
        let key = SavedWord.makeKey(term: content.source, language: story.language)
        if let existing = savedWords.first(where: { $0.key == key }) {
            modelContext.delete(existing)
        } else if let translation = content.translation {
            SavedWord.upsert(term: content.source, translation: translation, language: story.language,
                             context: content.context, storyID: story.id, in: modelContext)
        }
    }

    // MARK: - Page state

    private struct PageKey: Equatable {
        var index: Int
        var text: String
    }

    private var pageKey: PageKey {
        PageKey(index: pageIndex, text: currentPage?.text ?? "")
    }

    private func rebuildPage() {
        if !pages.isEmpty, !pages.indices.contains(pageIndex) {
            pageIndex = pages.count - 1
            return   // onChange(of: pageKey) runs again with the clamped index
        }
        translationTask?.cancel()
        card = nil
        frames.frames = [:]
        if let currentPage {
            let paragraphs = PageCleaner.clean(currentPage.paragraphs, title: story.title)
            let newPage = ReaderPage(paragraphs: paragraphs, language: story.language)
            page = newPage
            selection = SelectionModel(page: newPage)
        } else {
            page = nil
            selection = nil
        }
        recomputeUnderlines()
    }

    private func recomputeUnderlines() {
        underlined = page?.tokenIndices(matching: savedWords.map(\.term)) ?? []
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
            Button { pageIndex -= 1 } label: {
                Label("Previous Page", systemImage: "chevron.left")
            }
            .disabled(pageIndex == 0)
            .keyboardShortcut(.leftArrow, modifiers: [])

            Spacer()
            Text("Page \(pageIndex + 1) of \(pages.count)")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer()

            Button { pageIndex += 1 } label: {
                Label("Next Page", systemImage: "chevron.right")
            }
            .disabled(pageIndex >= pages.count - 1)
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
                Button { showOriginal = true } label: {
                    Label("Original Photo", systemImage: "photo")
                }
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
        }
    }

    private var originalPhotoSheet: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Page \(pageIndex + 1)").font(.headline)
                Spacer()
                Button("Done") { showOriginal = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            ScrollView {
                if let data = currentPage?.imageData, let image = Image(data: data) {
                    image
                        .resizable()
                        .scaledToFit()
                        .padding()
                }
            }
        }
        .frame(minWidth: 400, minHeight: 500)
    }
}
