import SwiftUI

/// Article Link…: paste a web address; `CaptureController.importArticle(from:)` fetches the page and
/// keeps only the article's text.
struct ArticleLinkSheet: View {
    let onImport: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    private var isValid: Bool { ArticleImporter.url(from: text) != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://nos.nl/artikel/…", text: $text)
                        .focused($focused)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                        .onSubmit { if isValid { onImport(text) } }
                        .accessibilityIdentifier("articleLinkField")
                    PasteButton(payloadType: URL.self) { urls in
                        if let url = urls.first { text = url.absoluteString }
                    }
                } footer: {
                    Text("Language Ape loads the page and keeps only the article's text: no menus, ads or comments. Articles behind a paywall or login can't be imported.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Article Link")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") { onImport(text) }
                        .disabled(!isValid)
                        .accessibilityIdentifier("articleLinkImport")
                }
            }
            .onAppear { focused = true }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 220)
        #endif
        .presentationDetents([.medium])
    }
}
