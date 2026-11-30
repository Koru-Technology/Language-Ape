import SwiftData
import SwiftUI

@main
struct LanguageApeApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
        }
        .modelContainer(for: [Story.self, StoryPage.self, SavedWord.self])
    }
}
