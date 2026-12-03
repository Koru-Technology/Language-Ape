import SwiftData
import SwiftUI

/// Runs OCR on each captured page in order (pages from a PDF's text layer, an EPUB or an article
/// arrive with their text), then lets the user fix the text and title before saving.
struct ImportReviewView: View {
    let sources: [ImportedPage]
    var suggestedTitle: String? = nil
    var appendingTo: Story? = nil

    /// Long imports (a book) only show this many pages for editing; the rest are saved as they are and
    /// can be fixed later in the reader.
    static let maxEditablePages = 20

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var pages: [ReviewPage] = []
    @State private var title = ""
    @State private var titleEdited = false
    @State private var saveError: String?


    private var isRecognizing: Bool {
        pages.contains { $0.state == .pending || $0.state == .recognizing }
    }

    private var finishedCount: Int {
        pages.filter { $0.state != .pending && $0.state != .recognizing }.count
    }

    var body: some View {
        NavigationStack {
            Form {
                if appendingTo == nil {
                    Section("Title") {
                        TextField("Title", text: Binding(
                            get: { title },
                            set: { title = $0; titleEdited = true }))
                    }
                }
                if isRecognizing {
                    Section {
                        ProgressView(value: Double(finishedCount), total: Double(max(pages.count, 1))) {
                            Text("Recognizing page \(min(finishedCount + 1, pages.count)) of \(pages.count)…")
                        }
                    }
                }
                ForEach(pages.prefix(Self.maxEditablePages)) { page in
                    if let index = pages.firstIndex(where: { $0.id == page.id }) {
                        Section(pageHeader(for: page)) {
                            PageReviewRow(page: $pages[index], retry: { retry(page.id) })
                        }
                    }
                }
                if pages.count > Self.maxEditablePages {
                    Section {
                        Text("…and \(pages.count - Self.maxEditablePages) more pages. You can fix any page later with Edit Pages in the reader.")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("morePagesNote")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(appendingTo == nil ? "New Story" : "Add Pages")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(isRecognizing || pages.isEmpty)
                }
            }
            .alert("Couldn't save", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK") { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
        }
        .interactiveDismissDisabled(isRecognizing)
        .task { await start() }
    }

    private func pageHeader(for page: ReviewPage) -> String {
        guard let index = pages.firstIndex(where: { $0.id == page.id }) else { return "Page" }
        return pages.count > 1 ? "Page \(index + 1)" : "Page"
    }

    // MARK: - Recognition

    private func start() async {
        guard pages.isEmpty else { return }
        if let suggestedTitle, !suggestedTitle.isEmpty, appendingTo == nil { title = suggestedTitle }
        var prepared: [ReviewPage] = []
        for (index, source) in sources.enumerated() {
            // Thumbnails only for pages that will be shown.
            var thumbnail: CGImage?
            if index < Self.maxEditablePages, let data = source.imageData {
                thumbnail = await PageImageProcessing.thumbnail(from: data)
            }
            if let text = source.text {
                prepared.append(ReviewPage(imageData: source.imageData, thumbnail: thumbnail, text: text,
                                           state: .done, needsOCR: false))
            } else if let data = source.imageData {
                prepared.append(ReviewPage(imageData: data, thumbnail: thumbnail))
            }
        }
        pages = prepared
        for id in prepared.filter(\.needsOCR).map(\.id) {
            await recognize(id)
        }
        removeRunningHeaders()
    }

    /// The title that page text is cleaned against: the story's when appending, else the title field.
    private var cleaningTitle: String? {
        let value = (appendingTo?.title ?? title).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    /// Strip headers/footers repeated across the recognized pages (e.g. a chapter name on every page).
    private func removeRunningHeaders() {
        // Only OCR'd pages: text sources were cleaned by their importer, and an EPUB's chapter
        // headings ("Hoofdstuk 1", "Hoofdstuk 2") would look like a running header.
        let done = pages.indices.filter { pages[$0].state == .done && pages[$0].needsOCR }
        guard done.count >= 2 else { return }
        let cleaned = PageCleaner.removeRunningHeaders(done.map { PageCleaner.paragraphs(of: pages[$0].text) })
        for (index, paragraphs) in zip(done, cleaned) {
            pages[index].text = paragraphs.joined(separator: "\n\n")
        }
    }

    private func retry(_ id: ReviewPage.ID) {
        Task { await recognize(id) }
    }

    private func recognize(_ id: ReviewPage.ID) async {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        pages[index].state = .recognizing
        guard let data = pages[index].imageData else { return }
        let outcome: Result<RecognizedPage, Error>
        do {
            outcome = .success(try await TextRecognizer.recognizePage(imageData: data))
        } catch {
            outcome = .failure(error)
        }
        // The page may have been removed while OCR was running.
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        switch outcome {
        case .success(let recognized):
            // Drop the title heading and page numbers; the reader shows the title in the nav bar.
            let result = PageImport.clean(recognized,
                                          isFirstPageOfNewStory: index == 0 && appendingTo == nil,
                                          storyTitle: cleaningTitle)
            if let suggested = result.suggestedTitle, !titleEdited, suggestedTitle?.isEmpty ?? true {
                title = suggested
            }
            pages[index].text = result.text
            pages[index].state = .done
        case .failure(let error):
            pages[index].state = .failed(error.localizedDescription)
        }
    }

    // MARK: - Saving

    private func save() {
        let cleaned = pages.map { ($0.text.trimmingCharacters(in: .whitespacesAndNewlines), $0.imageData) }
        if let story = appendingTo {
            for (text, image) in cleaned { story.appendPage(text: text, imageData: image) }
        } else {
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let story = Story(title: trimmedTitle.isEmpty ? "Untitled" : trimmedTitle)
            modelContext.insert(story)
            for (text, image) in cleaned { story.appendPage(text: text, imageData: image) }
        }
        do {
            try modelContext.save()
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

struct ReviewPage: Identifiable {
    enum State: Equatable {
        case pending
        case recognizing
        case done
        case failed(String)
    }

    let id = UUID()
    /// The page's photo (kept with the page), or nil for text from a PDF, EPUB or article.
    let imageData: Data?
    let thumbnail: CGImage?
    var text = ""
    var state: State = .pending
    /// Whether the text comes from OCR on `imageData`.
    var needsOCR = true
}

private struct PageReviewRow: View {
    @Binding var page: ReviewPage
    let retry: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At accessibility sizes the thumbnail goes above the text so the editor keeps its width.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            if page.imageData != nil { thumbnail }
            VStack(alignment: .leading, spacing: 8) {
                switch page.state {
                case .pending:
                    Label("Waiting…", systemImage: "clock").foregroundStyle(.secondary)
                case .recognizing:
                    HStack { ProgressView().controlSize(.small); Text("Recognizing text…") }
                        .foregroundStyle(.secondary)
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    HStack {
                        Button("Retry", systemImage: "arrow.clockwise", action: retry)
                        Text("or type the text below.").foregroundStyle(.secondary)
                    }
                    .font(.callout)
                case .done:
                    EmptyView()
                }
                if page.state == .done || isFailed {
                    TextEditor(text: $page.text)
                        .font(.body)
                        .frame(minHeight: 180)
                        .scrollContentBackground(.hidden)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var isFailed: Bool {
        if case .failed = page.state { true } else { false }
    }

    @ViewBuilder private var thumbnail: some View {
        Group {
            if let image = page.thumbnail {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
            }
        }
        .frame(width: 96)
        .frame(maxHeight: 140)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
