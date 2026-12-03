import SwiftData
import SwiftUI

@main
struct LanguageApeApp: App {
    @State private var appState: AppState
    private let container: ModelContainer
    private let maintenance: LibraryMaintenance
    private let settingsSync: SettingsSync?

    init() {
        #if DEBUG
        if let testing = UITestingConfiguration.current {
            testing.applyGlobalSettings()
            _appState = State(initialValue: testing.makeAppState())
            container = Self.makeContainer { try testing.makeContainer() }
            maintenance = LibraryMaintenance(container: container)
            settingsSync = nil
            return
        }
        #endif
        _appState = State(initialValue: AppState())
        // When the app only hosts unit tests, keep the user's library out of it.
        container = Self.makeContainer { try ModelContainer.languageApe(inMemory: RuntimeMode.isHostingUnitTests) }
        maintenance = LibraryMaintenance(container: container)
        settingsSync = CloudSync.isEnabled ? SettingsSync() : nil
        if !RuntimeMode.isHostingUnitTests {
            maintenance.start()
            settingsSync?.start()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
        }
        .modelContainer(container)
        .commands { LanguageApeCommands(appState: appState) }
        #if os(macOS)
        Window("Acknowledgements", id: CreditsView.windowID) {
            CreditsView(showsDoneButton: false)
        }
        .windowResizability(.contentSize)
        Settings {
            SettingsView()
        }
        #endif
    }

    private static func makeContainer(_ make: () throws -> ModelContainer) -> ModelContainer {
        do {
            return try make()
        } catch {
            fatalError("Couldn't open the Language Ape library: \(error)")
        }
    }
}
