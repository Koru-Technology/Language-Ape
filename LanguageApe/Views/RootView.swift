import SwiftData
import SwiftUI

enum SidebarItem: String, Hashable, CaseIterable, Identifiable {
    case library, vocabulary
    var id: Self { self }

    var title: String {
        switch self {
        case .library: "Library"
        case .vocabulary: "Study List"
        }
    }

    var systemImage: String {
        switch self {
        case .library: "books.vertical"
        case .vocabulary: "star"
        }
    }
}

/// App shell: sidebar (Library | Study List), and a welcome screen that blocks the app until
/// the Dutch translation pack is installed.
struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: SidebarItem? = .library
    @State private var path = NavigationPath()
    @State private var showCredits = false
    @State private var showSettings = false
    @AppStorage(ReaderAppearance.Key.theme) private var globalTheme = ReaderAppearance.defaultTheme.rawValue

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.title, systemImage: item.systemImage)
            }
            .navigationTitle("Language Ape")
        } detail: {
            NavigationStack(path: $path) {
                detail
                    .navigationDestination(for: Story.self) { story in
                        ReaderView(story: story, translator: appState.makeTranslator())
                    }
                    .toolbar {
                        if appState.isDutchInstalled {
                            ToolbarItem(placement: .secondaryAction) {
                                Button("Show Tips", systemImage: "lightbulb") { appState.showTips() }
                            }
                        }
                        #if os(iOS)
                        ToolbarItem(placement: .secondaryAction) {
                            Button("Settings", systemImage: "gearshape") { showSettings = true }
                        }
                        ToolbarItem(placement: .secondaryAction) {
                            Button("Acknowledgements", systemImage: "info.circle") { showCredits = true }
                        }
                        #endif
                    }
            }
        }
        .task { await appState.refreshStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await appState.refreshStatus() } }
        }
        .onChange(of: selection) {
            // Switching sections resets the stack, unless the switch was to open a story.
            var newPath = NavigationPath()
            if let story = storyToOpen { newPath.append(story) }
            storyToOpen = nil
            path = newPath
        }
        .onChange(of: appState.pendingStoryID) { _, id in
            guard let id else { return }
            let location = appState.pendingStoryLocation
            appState.pendingStoryID = nil
            appState.pendingStoryLocation = nil
            openStory(id: id, at: location)
        }
        .sheet(isPresented: Binding(
            get: { appState.shouldShowOnboarding },
            set: { if !$0 { appState.finishOnboarding() } })) {
            OnboardingView { appState.finishOnboarding() }
        }
        .sheet(isPresented: $showCredits) { CreditsView() }
        .sheet(isPresented: $showSettings) { SettingsView(showsDoneButton: true) }
        // Leaving the reader: switch back to the global theme as the back navigation starts, not
        // after the reader has disappeared, so the Library never shows in the story's theme.
        .onChange(of: path) { _, newPath in
            if newPath.isEmpty { appState.activeReaderTheme = nil }
        }
        // One place decides light/dark for the whole window: the open story's theme, else the
        // global one. The change crossfades (see WindowColorScheme).
        .windowColorScheme((appState.activeReaderTheme
                            ?? ReaderTheme(rawValue: globalTheme) ?? ReaderAppearance.defaultTheme).colorScheme)
    }

    @Environment(\.modelContext) private var modelContext
    /// A story to push once the sidebar has switched to Library (see `onChange(of: selection)`).
    @State private var storyToOpen: Story?

    private func openStory(id: UUID, at location: StoryLocation? = nil) {
        let descriptor = FetchDescriptor<Story>(predicate: #Predicate { $0.id == id })
        guard let story = try? modelContext.fetch(descriptor).first else { return }
        if let location {
            // The reader restores the saved reading position, so move it to the requested place.
            story.lastPageIndex = location.pageIndex
            story.lastParagraphIndex = location.paragraphIndex
        }
        if selection == .library {
            var newPath = NavigationPath()
            newPath.append(story)
            path = newPath
        } else {
            // Pushing now would be undone by the selection change, so push in its onChange.
            storyToOpen = story
            selection = .library
        }
    }

    @ViewBuilder private var detail: some View {
        if !appState.isDutchInstalled {
            WelcomeView()
        } else {
            switch selection ?? .library {
            case .library: LibraryView()
            case .vocabulary: VocabularyView()
            }
        }
    }
}
