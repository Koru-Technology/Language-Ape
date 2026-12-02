import SwiftUI
@preconcurrency import Translation

/// Explains that `language` needs its translation pack, triggers the system download prompt via
/// `.translationTask { try await $0.prepareTranslation() }`, then calls `appState.refreshStatuses()`
/// and dismisses itself once the pack is installed.
struct InstallLanguageSheet: View {
    let language: StudyLanguage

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
            Text(language.flag)
                .font(.system(size: flagSize))
                .accessibilityHidden(true)
            Text("Download \(language.displayName)")
                .font(.title2.bold())
            Text("Language Ape translates words with Apple's on-device \(language.displayName) language pack. Once it's downloaded, translations work offline and your text never leaves this device.")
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
            .disabled(isWorking || appState.status(of: language) == .unsupported)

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
            await appState.refreshStatuses()
            if appState.status(of: language) == .installed { dismiss() }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #endif
    }

    private func startDownload() {
        message = nil
        isWorking = true
        if config == nil {
            config = .init(source: language.localeLanguage, target: appState.nativeLanguage)
        } else {
            config?.invalidate()   // re-run the translation task after a failed attempt
        }
    }

    private func finish(error: Error?) async {
        await appState.refreshStatuses()
        isWorking = false
        if appState.status(of: language) == .installed {
            dismiss()
        } else if let error {
            message = "The download didn't finish: \(error.localizedDescription)"
        } else {
            message = "The language isn't installed yet. If the download is still running, try again in a moment."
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
