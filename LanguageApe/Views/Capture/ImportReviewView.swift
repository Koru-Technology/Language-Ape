import SwiftData
import SwiftUI

/// Runs OCR on each captured page in order, then lets the user fix the text and title before saving.
struct ImportReviewView: View {
    let images: [Data]
    var appendingTo: Story? = nil

    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var pages: [ReviewPage] = []
    @State private var title = ""
    @State private var titleEdited = false
    @State private var saveError: String?

    private var language: StudyLanguage { appendingTo?.language ?? appState.language }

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
                ForEach($pages) { $page in
                    Section(pageHeader(for: page)) {
                        PageReviewRow(page: $page, retry: { retry(page.id) })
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
        var prepared: [ReviewPage] = []
        for data in images {
            prepared.append(ReviewPage(imageData: data, thumbnail: await PageImageProcessing.thumbnail(from: data)))
        }
        pages = prepared
        for id in prepared.map(\.id) {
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
        let done = pages.indices.filter { pages[$0].state == .done }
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
        let data = pages[index].imageData
        let outcome: Result<RecognizedPage, Error>
        do {
            outcome = .success(try await TextRecognizer.recognizePage(imageData: data, language: language))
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
                                          storyTitle: cleaningTitle,
                                          usesSpaces: language.usesSpaces)
            if let suggested = result.suggestedTitle, !titleEdited { title = suggested }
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
            let story = Story(title: trimmedTitle.isEmpty ? "Untitled" : trimmedTitle, language: language)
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
    let imageData: Data
    let thumbnail: CGImage?
    var text = ""
    var state: State = .pending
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
            thumbnail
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
