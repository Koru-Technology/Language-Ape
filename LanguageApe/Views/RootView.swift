import SwiftData
import SwiftUI

enum SidebarItem: String, Hashable, CaseIterable, Identifiable {
    case library, vocabulary
    var id: Self { self }

    var title: String {
        switch self {
        case .library: "Library"
        case .vocabulary: "Saved Words"
        }
    }

    var systemImage: String {
        switch self {
        case .library: "books.vertical"
        case .vocabulary: "star"
        }
    }
}

/// App shell: sidebar (Library | Saved Words), language picker in the toolbar,
/// and a gate that blocks the app until the chosen language's pack is installed.
struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: SidebarItem? = .library
    @State private var path = NavigationPath()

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
                        ReaderView(story: story)
                    }
                    .toolbar {
                        ToolbarItem(placement: .principal) { LanguagePicker() }
                    }
            }
        }
        .task { await appState.refreshStatuses() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await appState.refreshStatuses() } }
        }
        .onChange(of: selection) { if !openingStory { path = NavigationPath() } }
        .onChange(of: appState.language) { path = NavigationPath() }
        .onChange(of: appState.pendingStoryID) { _, id in
            guard let id else { return }
            appState.pendingStoryID = nil
            openStory(id: id)
        }
    }

    @Environment(\.modelContext) private var modelContext
    @State private var openingStory = false

    private func openStory(id: UUID) {
        let descriptor = FetchDescriptor<Story>(predicate: #Predicate { $0.id == id })
        guard let story = try? modelContext.fetch(descriptor).first else { return }
        openingStory = true
        selection = .library
        var newPath = NavigationPath()
        newPath.append(story)
        path = newPath
        Task { @MainActor in openingStory = false }
    }

    @ViewBuilder private var detail: some View {
        if appState.needsLanguageChoice || !appState.isCurrentLanguageInstalled {
            LanguageGateView()
        } else {
            switch selection ?? .library {
            case .library: LibraryView()
            case .vocabulary: VocabularyView()
            }
        }
    }
}
