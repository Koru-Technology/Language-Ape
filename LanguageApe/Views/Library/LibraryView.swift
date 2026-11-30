import SwiftData
import SwiftUI

/// Stories for `appState.language`. Rows are `NavigationLink(value: story)`.
/// Toolbar holds `CaptureMenu()`. Applies `.storyImportDropTarget()` (macOS drag/paste import).
struct LibraryView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        StoryList(language: appState.language)
            .id(appState.language)
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { CaptureMenu() }
                #if DEBUG
                ToolbarItem(placement: .secondaryAction) {
                    SampleStoryButton(language: appState.language)
                }
                #endif
            }
            .storyImportDropTarget()
    }
}

/// The list itself, initialized with the language so `@Query` can filter on it.
private struct StoryList: View {
    let language: StudyLanguage
    @Query private var stories: [Story]
    @Environment(\.modelContext) private var modelContext

    @State private var renaming: Story?
    @State private var newTitle = ""

    init(language: StudyLanguage) {
        self.language = language
        let code = language.code
        _stories = Query(
            filter: #Predicate<Story> { $0.languageCode == code },
            sort: [SortDescriptor(\Story.createdAt, order: .reverse)])
    }

    /// Most recently opened first, then newest.
    private var sortedStories: [Story] {
        stories.sorted { ($0.lastOpenedAt ?? $0.createdAt) > ($1.lastOpenedAt ?? $1.createdAt) }
    }

    var body: some View {
        Group {
            if stories.isEmpty {
                ContentUnavailableView {
                    Label("No \(language.displayName) Stories", systemImage: "doc.text.viewfinder")
                } description: {
                    Text(emptyDescription)
                }
            } else {
                List {
                    ForEach(sortedStories) { story in
                        NavigationLink(value: story) {
                            StoryRow(story: story)
                        }
                        .contextMenu {
                            Button("Rename…", systemImage: "pencil") { beginRename(story) }
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(story) }
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(story) }
                            Button("Rename", systemImage: "pencil") { beginRename(story) }
                                .tint(.accentColor)
                        }
                    }
                    .onDelete { offsets in
                        let targets = offsets.map { sortedStories[$0] }
                        targets.forEach(delete)
                    }
                }
            }
        }
        .alert("Rename Story", isPresented: renameBinding) {
            TextField("Title", text: $newTitle)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") {
                let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if let story = renaming, !title.isEmpty { story.title = title }
                renaming = nil
            }
        }
    }

    private var emptyDescription: String {
        #if os(iOS)
        "Tap + to scan a page or choose a photo of \(language.displayName) text."
        #else
        "Click + to import a photo of \(language.displayName) text, or drop an image here."
        #endif
    }

    private var renameBinding: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    private func beginRename(_ story: Story) {
        newTitle = story.title
        renaming = story
    }

    private func delete(_ story: Story) {
        modelContext.delete(story)
    }
}

#if DEBUG
/// Inserts a short sample story so the reader can be tried without OCR.
private struct SampleStoryButton: View {
    let language: StudyLanguage
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        Button("Add Sample Story", systemImage: "text.badge.plus") {
            let sample = SampleStories.sample(for: language)
            let story = Story(title: sample.title, language: language)
            modelContext.insert(story)
            story.appendPage(text: sample.text, imageData: nil)
        }
    }
}

enum SampleStories {
    static func sample(for language: StudyLanguage) -> (title: String, text: String) {
        switch language {
        case .spanish:
            ("Un día en el mercado", """
            Cada sábado por la mañana, María va al mercado con su abuela. Compran tomates rojos, \
            pan recién hecho y un poco de queso. El vendedor siempre les regala una naranja.

            Después de las compras, se sientan en un café pequeño de la plaza. La abuela pide un \
            café con leche y María bebe un chocolate caliente mientras miran a la gente pasar.
            """)
        case .dutch:
            ("Een dag aan zee", """
            Op zondag fietsen Pieter en zijn zus naar het strand. Het waait hard, maar de zon \
            schijnt en de lucht is helder blauw. Ze nemen boterhammen met kaas mee.

            Aan het eind van de middag drinken ze warme chocolademelk in een strandtent. Daarna \
            fietsen ze moe maar tevreden terug naar huis, met de wind in de rug.
            """)
        case .japanese:
            ("公園の朝", """
            毎朝、私は近くの公園を散歩します。公園には大きな桜の木があって、春になるととてもきれいです。\
            犬と散歩している人もたくさんいます。

            散歩のあと、駅の前のパン屋で朝ごはんを買います。焼きたてのパンはとてもおいしいです。\
            それから電車に乗って会社へ行きます。
            """)
        }
    }
}
#endif
