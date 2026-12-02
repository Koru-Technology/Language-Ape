import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Self-contained "+" toolbar control: presents scanner (iOS) / photo picker / file importer,
/// runs OCR, shows `ImportReviewView`, and saves. With `appendingTo`, pages are added to that story
/// instead of creating a new one.
struct CaptureMenu: View {
    var appendingTo: Story? = nil

    @State private var showPhotoPicker = false
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var showScanner = false
    @State private var isLoading = false
    @State private var request: ImportRequest?
    @State private var errorMessage: String?

    var body: some View {
        Menu {
            #if os(iOS)
            if DocumentScanner.isSupported {
                Button("Scan Pages", systemImage: "doc.viewfinder") { showScanner = true }
            }
            #endif
            Button("Choose Photos", systemImage: "photo.on.rectangle") { showPhotoPicker = true }
            #if os(macOS)
            Button("Import Images…", systemImage: "folder") { showFileImporter = true }
            #endif
        } label: {
            if isLoading {
                ProgressView().controlSize(.small)
            } else {
                Label(appendingTo == nil ? "New Story" : "Add Page", systemImage: "plus")
            }
        }
        .disabled(isLoading)
        .focusedSceneValue(appendingTo == nil ? \.newStoryImport : \.addPageImport,
                           isLoading ? nil : ImportAction(run: openDefaultImporter))
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoSelection,
                      maxSelectionCount: 20, selectionBehavior: .ordered, matching: .images)
        .onChange(of: photoSelection) { _, items in
            guard !items.isEmpty else { return }
            photoSelection = []
            Task { await importPhotos(items) }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.image],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): Task { await importFiles(urls) }
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showScanner) {
            DocumentScanner(
                onFinish: { pages in
                    showScanner = false
                    Task { await startReview(with: pages) }
                },
                onCancel: { showScanner = false })
            .ignoresSafeArea()
        }
        #endif
        .importReviewSheet($request)
        .alert("Couldn't import", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    /// The menu-bar import: a file picker on Mac, the photo library elsewhere.
    private func openDefaultImporter() {
        #if os(macOS)
        showFileImporter = true
        #else
        showPhotoPicker = true
        #endif
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        isLoading = true
        var raw: [Data] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) { raw.append(data) }
        }
        await startReview(with: raw)
    }

    private func importFiles(_ urls: [URL]) async {
        isLoading = true
        let raw = urls.compactMap { url -> Data? in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: url)
        }
        await startReview(with: raw)
    }

    private func startReview(with raw: [Data]) async {
        isLoading = true
        defer { isLoading = false }
        guard !raw.isEmpty else { return }
        let pages = await PageImageProcessing.pages(from: raw)
        guard !pages.isEmpty else {
            errorMessage = "None of the selected images could be read."
            return
        }
        request = ImportRequest(images: pages, appendingTo: appendingTo)
    }
}

extension View {
    /// macOS: accept dropped/pasted images and start the same import flow. No-op on iOS.
    func storyImportDropTarget() -> some View {
        #if os(macOS)
        modifier(StoryImportDropModifier())
        #else
        self
        #endif
    }
}

#if os(macOS)
private struct StoryImportDropModifier: ViewModifier {
    @State private var request: ImportRequest?
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .dropDestination(for: ImportedImage.self) { items, _ in
                start(items)
                return !items.isEmpty
            } isTargeted: { isTargeted = $0 }
            .pasteDestination(for: ImportedImage.self) { items in
                start(items)
            }
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
            .importReviewSheet($request)
    }

    private func start(_ items: [ImportedImage]) {
        let raw = items.map(\.data)
        guard !raw.isEmpty else { return }
        Task {
            let pages = await PageImageProcessing.pages(from: raw)
            if !pages.isEmpty { request = ImportRequest(images: pages, appendingTo: nil) }
        }
    }
}
#endif
