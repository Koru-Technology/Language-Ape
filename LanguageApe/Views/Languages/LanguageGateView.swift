import SwiftUI

/// Shown instead of Library/Vocabulary on first launch (pick a language) and whenever the
/// selected language's translation pack isn't installed (offers download via InstallLanguageSheet content).
struct LanguageGateView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if appState.needsLanguageChoice {
            WelcomeView()
        } else {
            NotInstalledView()
        }
    }
}

// MARK: - First launch

private struct WelcomeView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text("Welcome to Language Ape")
                        .font(.largeTitle.bold())
                    Text("Photograph a page, then tap any word to translate it. Which language are you learning?")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 32)

                VStack(spacing: 12) {
                    ForEach(StudyLanguage.allCases) { language in
                        LanguageCard(language: language, status: appState.status(of: language)) {
                            appState.language = language
                            appState.needsLanguageChoice = false
                        }
                    }
                }
                .frame(maxWidth: 480)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct LanguageCard: View {
    let language: StudyLanguage
    let status: PackStatus
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var flagSize: CGFloat = 40

    var body: some View {
        Button(action: action) {
            // Stack vertically at accessibility sizes so names and status don't get squeezed.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 16))
            layout {
                Text(language.flag)
                    .font(.system(size: flagSize))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.displayName)
                        .font(.title3.weight(.semibold))
                    Text(language.nativeName)
                        .foregroundStyle(.secondary)
                }
                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                if status == .unknown {
                    ProgressView().controlSize(.small)
                } else {
                    Label(status.label, systemImage: status.systemImage)
                        .font(.caption)
                        .foregroundStyle(status == .installed ? Color.green : Color.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(status == .unsupported)
        .opacity(status == .unsupported ? 0.5 : 1)
    }
}

// MARK: - Pack missing

private struct NotInstalledView: View {
    @Environment(AppState.self) private var appState
    @State private var showInstall = false

    var body: some View {
        let language = appState.language
        switch appState.status(of: language) {
        case .unknown:
            ProgressView("Checking \(language.displayName)…")
        case .unsupported:
            ContentUnavailableView {
                Label("\(language.displayName) isn't available", systemImage: "xmark.circle")
            } description: {
                Text("This device can't translate \(language.displayName). Choose another language from the menu at the top.")
            } actions: {
                chooseAnother
            }
        case .installed, .downloadable:
            ContentUnavailableView {
                Label("Download \(language.displayName) to start reading", systemImage: "arrow.down.circle")
            } description: {
                Text("Translations run on your device with Apple's \(language.displayName) language pack.")
            } actions: {
                Button("Download \(language.displayName)") { showInstall = true }
                    .buttonStyle(.borderedProminent)
                chooseAnother
            }
            .sheet(isPresented: $showInstall) {
                InstallLanguageSheet(language: language)
            }
        }
    }

    private var chooseAnother: some View {
        Button("Choose Another Language") { appState.needsLanguageChoice = true }
    }
}
