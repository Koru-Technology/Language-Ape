import SwiftUI

/// An import the menu bar can trigger, published by the visible `CaptureMenu`.
struct ImportAction {
    let run: () -> Void
}

extension FocusedValues {
    /// Library's "New Story" capture menu.
    @Entry var newStoryImport: ImportAction?
    /// Reader's "Add Page" capture menu.
    @Entry var addPageImport: ImportAction?
}

/// Menu bar commands (Mac, and iPad with a keyboard): new story, add page, and tips.
struct LanguageApeCommands: Commands {
    let appState: AppState

    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.newStoryImport) private var newStoryImport
    @FocusedValue(\.addPageImport) private var addPageImport

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Story from Images…") { newStoryImport?.run() }
                .keyboardShortcut("n")
                .disabled(newStoryImport == nil)
            Button("Add Page from Images…") { addPageImport?.run() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(addPageImport == nil)
        }
        #if os(macOS)
        CommandGroup(after: .appInfo) {
            Button("Acknowledgements") { openWindow(id: CreditsView.windowID) }
        }
        #endif
        CommandGroup(after: .help) {
            Button("Language Ape Tips") { appState.showTips() }
                .disabled(!appState.isDutchInstalled)
        }
    }
}
