import SwiftData
import SwiftUI

@main
struct LanguageApeApp: App {
    @State private var appState: AppState
    private let container: ModelContainer

    init() {
        #if DEBUG
        if let testing = UITestingConfiguration.current {
            testing.applyGlobalSettings()
            _appState = State(initialValue: testing.makeAppState())
            container = Self.makeContainer { try testing.makeContainer() }
            return
        }
        #endif
        _appState = State(initialValue: AppState())
        // When the app only hosts unit tests, keep the user's library out of it.
        container = Self.makeContainer { try ModelContainer.languageApe(inMemory: Self.isHostingUnitTests) }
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

    private static var isHostingUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
    }

    private static func makeContainer(_ make: () throws -> ModelContainer) -> ModelContainer {
        do {
            return try make()
        } catch {
            fatalError("Couldn't open the Language Ape library: \(error)")
        }
    }
}
