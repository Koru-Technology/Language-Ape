import SwiftUI

/// Toolbar menu listing every `StudyLanguage` with its `PackStatus` badge; sets `appState.language`.
struct LanguagePicker: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Menu {
            ForEach(StudyLanguage.allCases) { language in
                let status = appState.status(of: language)
                Button {
                    appState.language = language
                    appState.needsLanguageChoice = false
                } label: {
                    Label {
                        Text("\(language.flag) \(language.displayName)")
                        Text("\(language.nativeName) · \(status.label)")
                    } icon: {
                        Image(systemName: language == appState.language ? "checkmark" : status.systemImage)
                    }
                }
                .disabled(status == .unsupported)
            }
            Divider()
            Button("Show Tips", systemImage: "lightbulb") { appState.showTips() }
                .disabled(appState.needsLanguageChoice || !appState.isCurrentLanguageInstalled)
        } label: {
            HStack(spacing: 6) {
                Text(appState.language.flag)
                Text(appState.language.displayName)
                    .fontWeight(.medium)
            }
        }
        .menuIndicator(.visible)
        .accessibilityLabel("Study language: \(appState.language.displayName)")
    }
}

extension PackStatus {
    var label: String {
        switch self {
        case .installed: "Installed"
        case .downloadable: "Download needed"
        case .unsupported: "Not available"
        case .unknown: "Checking…"
        }
    }

    var systemImage: String {
        switch self {
        case .installed: "checkmark.circle.fill"
        case .downloadable: "arrow.down.circle"
        case .unsupported: "xmark.circle"
        case .unknown: "ellipsis.circle"
        }
    }
}
