import SwiftData
import SwiftUI

/// The Dutch stories. Rows are `NavigationLink(value: story)`.
/// Toolbar holds `CaptureMenu()`. Applies `.storyImportDropTarget()` (macOS drag/paste import).
struct LibraryView: View {
    var body: some View {
        StoryList()
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { CaptureMenu() }
                #if DEBUG
                ToolbarItem(placement: .secondaryAction) {
                    SampleStoryButton()
                }
                #endif
            }
            .storyImportDropTarget()
    }
}

private struct StoryList: View {
    /// Only Dutch stories: libraries from when the app had several languages may hold others.
    @Query(filter: #Predicate<Story> { $0.languageCode == "nl" },
           sort: [SortDescriptor(\Story.createdAt, order: .reverse)])
    private var stories: [Story]
    @Environment(\.modelContext) private var modelContext

    @State private var renaming: Story?
    @State private var newTitle = ""

    /// Most recently opened first, then newest.
    private var sortedStories: [Story] {
        stories.sorted { ($0.lastOpenedAt ?? $0.createdAt) > ($1.lastOpenedAt ?? $1.createdAt) }
    }

    /// The story read most recently, if any has been opened.
    private var continueReading: Story? { Story.continueReading(in: stories) }

    var body: some View {
        Group {
            if stories.isEmpty {
                ContentUnavailableView {
                    Label("No Stories Yet", systemImage: "doc.text.viewfinder")
                } description: {
                    Text(emptyDescription)
                }
            } else {
                List {
                    if let story = continueReading {
                        Section("Continue Reading") {
                            NavigationLink(value: story) {
                                StoryRow(story: story, alwaysShowsProgress: true)
                            }
                            .accessibilityIdentifier("continueReading")
                        }
                    }
                    Section {
                        ForEach(sortedStories) { story in
                            NavigationLink(value: story) {
                                StoryRow(story: story)
                            }
                            .contextMenu {
                                Button("Rename…", systemImage: "pencil") { beginRename(story) }
                                Menu("Appearance", systemImage: "textformat.size") {
                                    StoryAppearanceMenu(story: story)
                                }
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
                    } header: {
                        if continueReading != nil { Text("All Stories") }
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
        "Tap + to scan a page or choose a photo of Dutch text."
        #else
        "Click + to import a photo of Dutch text, or drop an image here."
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
        story.deletePhotos()
        modelContext.delete(story)
    }
}

#if DEBUG
/// Inserts a short sample story so the reader can be tried without OCR.
private struct SampleStoryButton: View {
    @Environment(\.modelContext) private var modelContext
    @State private var next = 0

    var body: some View {
        Button("Add Sample Story", systemImage: "text.badge.plus") {
            let sample = SampleStories.all[next % SampleStories.all.count]
            next += 1
            let story = Story(title: sample.title)
            modelContext.insert(story)
            story.appendPage(text: sample.text, imageData: nil)
        }
    }
}

#endif
