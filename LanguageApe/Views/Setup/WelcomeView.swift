import SwiftUI

/// Shown instead of the Library and Study List until Apple's Dutch translation pack is installed:
/// on first launch, and again if the pack is removed.
struct WelcomeView: View {
    @Environment(AppState.self) private var appState
    @State private var showInstall = false

    var body: some View {
        switch appState.packStatus {
        case .unknown:
            ProgressView("Checking \(Dutch.displayName)…")
        case .unsupported:
            ContentUnavailableView {
                Label("\(Dutch.displayName) isn't available", systemImage: "xmark.circle")
            } description: {
                Text("This device can't translate \(Dutch.displayName) into your language.")
            }
        case .installed, .downloadable:
            ContentUnavailableView {
                Label("Welcome to Language Ape", systemImage: "book.pages")
            } description: {
                Text("""
                    Learn Dutch by reading. Photograph a page, then tap any word to translate it. \
                    Translations run on your device with Apple's \(Dutch.displayName) language pack.
                    """)
            } actions: {
                Button("Download \(Dutch.displayName)") { showInstall = true }
                    .buttonStyle(.borderedProminent)
            }
            .sheet(isPresented: $showInstall) {
                InstallDutchSheet()
            }
        }
    }
}
