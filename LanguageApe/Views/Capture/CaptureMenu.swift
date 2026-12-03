import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The import flow behind "New Story" and "Add Page": scanner (iOS), photo picker, file importer
/// (images, PDF, EPUB), article links, OCR, `ImportReviewView`, saving. The presentation state lives here, attached with
/// `.captureImporter(_:)` to a view that stays on screen, so the actions can also be offered from
/// inside another menu (the reader's options menu) whose content disappears when it closes.
@Observable
final class CaptureController {
    let appendingTo: Story?

    var showPhotoPicker = false
    var photoSelection: [PhotosPickerItem] = []
    var showFileImporter = false
    var showScanner = false
    var showArticleLink = false
    var isLoading = false
    var request: ImportRequest?
    var errorMessage: String?

    init(appendingTo: Story? = nil) {
        self.appendingTo = appendingTo
    }

    /// "New Story" or "Add Page".
    var title: String { appendingTo == nil ? "New Story" : "Add Page" }

    func scanPages() { showScanner = true }
    func choosePhotos() { showPhotoPicker = true }
    func importFile() { showFileImporter = true }
    func openArticleLink() { showArticleLink = true }

    /// What Import File… accepts.
    static let importableTypes: [UTType] = [.image, .pdf, .epub]

    /// The menu-bar import: a file picker on Mac, the photo library elsewhere.
    func openDefaultImporter() {
        #if os(macOS)
        showFileImporter = true
        #else
        showPhotoPicker = true
        #endif
    }

    func importPhotos(_ items: [PhotosPickerItem]) async {
        isLoading = true
        var raw: [Data] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) { raw.append(data) }
        }
        await startReview(with: raw)
    }

    /// Images, PDFs and EPUBs, in the order chosen. PDF and EPUB text is used as is; images (and
    /// PDF pages without text) are OCR'd in review.
    func importFiles(_ urls: [URL]) async {
        isLoading = true
        defer { isLoading = false }
        var document = ImportedDocument(title: nil, pages: [])
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                errorMessage = "Couldn't open \(url.lastPathComponent)."
                return
            }
            let type = UTType(filenameExtension: url.pathExtension.lowercased())
            do {
                if type?.conforms(to: .pdf) == true {
                    try document.append(await PDFImporter.document(from: data))
                } else if type?.conforms(to: .epub) == true {
                    try document.append(await EPUBImporter.document(from: data))
                } else if let page = await PageImageProcessing.pageJPEG(from: data) {
                    document.pages.append(.image(page))
                }
            } catch {
                errorMessage = urls.count > 1 ? "\(url.lastPathComponent): \(error.localizedDescription)"
                                              : error.localizedDescription
                return
            }
        }
        guard !document.pages.isEmpty else {
            errorMessage = "None of the selected files could be read."
            return
        }
        request = ImportRequest(document: document, appendingTo: appendingTo)
    }

    /// The Article Link sheet's Import: fetch the page and keep only the article's text.
    func importArticle(from text: String) async {
        guard let url = ArticleImporter.url(from: text) else {
            errorMessage = "That doesn't look like a web link."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            request = ImportRequest(document: try await ArticleImporter.document(from: url), appendingTo: appendingTo)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func startReview(with raw: [Data]) async {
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

/// The import choices as menu items (Scan Pages, Choose Photos, Import Images…).
struct CaptureMenuItems: View {
    let controller: CaptureController

    var body: some View {
        #if os(iOS)
        if DocumentScanner.isSupported {
            Button("Scan Pages", systemImage: "doc.viewfinder") { controller.scanPages() }
        }
        #endif
        Button("Choose Photos", systemImage: "photo.on.rectangle") { controller.choosePhotos() }
        Button("Import File…", systemImage: "doc") { controller.importFile() }
        Button("Article Link…", systemImage: "link") { controller.openArticleLink() }
    }
}

/// Self-contained "+" toolbar control (the library's New Story). With `appendingTo`, pages are
/// added to that story instead.
struct CaptureMenu: View {
    @State private var controller: CaptureController

    init(appendingTo: Story? = nil) {
        _controller = State(initialValue: CaptureController(appendingTo: appendingTo))
    }

    var body: some View {
        Menu {
            CaptureMenuItems(controller: controller)
        } label: {
            if controller.isLoading {
                ProgressView().controlSize(.small)
            } else {
                Label(controller.title, systemImage: "plus")
            }
        }
        .disabled(controller.isLoading)
        .captureImporter(controller)
    }
}

extension View {
    /// Attach the import flow's pickers, scanner, review sheet and error alert for `controller`,
    /// and publish its menu-bar action (⌘N for a new story, ⇧⌘N for a page).
    func captureImporter(_ controller: CaptureController) -> some View {
        modifier(CaptureImporterModifier(controller: controller))
    }
}

private struct CaptureImporterModifier: ViewModifier {
    @Bindable var controller: CaptureController

    func body(content: Content) -> some View {
        content
            .focusedSceneValue(controller.appendingTo == nil ? \.newStoryImport : \.addPageImport,
                               controller.isLoading ? nil : ImportAction(run: controller.openDefaultImporter))
            .photosPicker(isPresented: $controller.showPhotoPicker, selection: $controller.photoSelection,
                          maxSelectionCount: 20, selectionBehavior: .ordered, matching: .images)
            .onChange(of: controller.photoSelection) { _, items in
                guard !items.isEmpty else { return }
                controller.photoSelection = []
                Task { await controller.importPhotos(items) }
            }
            .fileImporter(isPresented: $controller.showFileImporter,
                          allowedContentTypes: CaptureController.importableTypes,
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): Task { await controller.importFiles(urls) }
                case .failure(let error): controller.errorMessage = error.localizedDescription
                }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $controller.showScanner) {
                DocumentScanner(
                    onFinish: { pages in
                        controller.showScanner = false
                        Task { await controller.startReview(with: pages) }
                    },
                    onCancel: { controller.showScanner = false })
                .ignoresSafeArea()
            }
            #endif
            .sheet(isPresented: $controller.showArticleLink) {
                ArticleLinkSheet { text in
                    controller.showArticleLink = false
                    Task { await controller.importArticle(from: text) }
                }
            }
            .importReviewSheet($controller.request)
            .alert("Couldn't import", isPresented: Binding(
                get: { controller.errorMessage != nil }, set: { if !$0 { controller.errorMessage = nil } })) {
                Button("OK") { controller.errorMessage = nil }
            } message: {
                Text(controller.errorMessage ?? "")
            }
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
