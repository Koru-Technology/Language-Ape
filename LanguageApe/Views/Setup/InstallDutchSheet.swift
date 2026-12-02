import SwiftUI
@preconcurrency import Translation

/// Explains that Language Ape needs Apple's Dutch translation pack, triggers the system download
/// prompt via `.translationTask { try await $0.prepareTranslation() }`, then calls
/// `appState.refreshStatus()` and dismisses itself once the pack is installed.
struct InstallDutchSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var config: TranslationSession.Configuration?
    @State private var isWorking = false
    @State private var message: String?
    @ScaledMetric(relativeTo: .largeTitle) private var flagSize: CGFloat = 64

    var body: some View {
        // Scrolls so the content isn't clipped at the largest Dynamic Type sizes.
        ScrollView {
        VStack(spacing: 20) {
            Text("🇳🇱")
                .font(.system(size: flagSize))
                .accessibilityHidden(true)
            Text("Download \(Dutch.displayName)")
                .font(.title2.bold())
            Text("Language Ape translates words with Apple's on-device \(Dutch.displayName) language pack. Once it's downloaded, translations work offline and your text never leaves this device.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            if let message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }

            Button(action: startDownload) {
                if isWorking {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Download").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isWorking || appState.packStatus == .unsupported)

            Text(Self.manageHint)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Not Now", role: .cancel) { dismiss() }
        }
        .padding(28)
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .translationTask(config) { session in
            do {
                try await session.prepareTranslation()
                await finish(error: nil)
            } catch {
                await finish(error: error)
            }
        }
        .task {
            // Already installed (e.g. via Settings)? Nothing to do.
            await appState.refreshStatus()
            if appState.isDutchInstalled { dismiss() }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #endif
    }

    private func startDownload() {
        message = nil
        isWorking = true
        if config == nil {
            config = .init(source: Dutch.language, target: appState.translationTarget)
        } else {
            config?.invalidate()   // re-run the translation task after a failed attempt
        }
    }

    private func finish(error: Error?) async {
        await appState.refreshStatus()
        isWorking = false
        if appState.isDutchInstalled {
            dismiss()
        } else if let error {
            message = "The download didn't finish: \(error.localizedDescription)"
        } else {
            message = "Dutch isn't installed yet. If the download is still running, try again in a moment."
        }
    }

    static var manageHint: String {
        #if os(iOS)
        "You can manage language packs in Settings › Apps › Translate › Downloaded Languages."
        #else
        "You can manage language packs in System Settings › General › Language & Region › Translation Languages."
        #endif
    }
}
