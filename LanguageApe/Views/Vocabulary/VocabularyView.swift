import SwiftData
import SwiftUI

/// The Study List: saved words, newest first, searchable, deletable.
struct VocabularyView: View {
    @State private var searchText = ""

    var body: some View {
        SavedWordList(searchText: searchText)
            .navigationTitle("Study List")
            .searchable(text: $searchText, prompt: "Search words, translations or notes")
    }
}

private struct SavedWordList: View {
    let searchText: String
    /// Only Dutch words: libraries from when the app had several languages may hold others.
    @Query(filter: #Predicate<SavedWord> { $0.languageCode == "nl" },
           sort: [SortDescriptor(\SavedWord.createdAt, order: .reverse)])
    private var words: [SavedWord]
    @Environment(\.modelContext) private var modelContext
    @State private var selection: SavedWord.ID?
    @State private var detail: SavedWord?

    private var filtered: [SavedWord] {
        words.filter {
            SavedWordDisplay.matches(searchText, term: $0.term, translation: $0.translation, note: $0.note)
        }
    }

    var body: some View {
        Group {
            if words.isEmpty {
                ContentUnavailableView {
                    Label("Your Study List Is Empty", systemImage: "star")
                } description: {
                    Text("While reading, select a word or phrase and tap the star to add it to your study list.")
                }
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                List(selection: $selection) {
                    ForEach(filtered) { word in
                        Button { detail = word } label: {
                            SavedWordRow(word: word)
                        }
                        .buttonStyle(.plain)
                        .tag(word.id)
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(word) }
                        }
                    }
                    .onDelete { offsets in
                        offsets.map { filtered[$0] }.forEach(delete)
                    }
                }
                #if os(macOS)
                .onDeleteCommand {
                    if let id = selection, let word = words.first(where: { $0.id == id }) {
                        delete(word)
                    }
                }
                #endif
            }
        }
        .sheet(item: $detail) { word in
            SavedWordDetail(word: word)
        }
    }

    private func delete(_ word: SavedWord) {
        if selection == word.id { selection = nil }
        modelContext.delete(word)
    }
}

private struct SavedWordRow: View {
    let word: SavedWord

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(word.term).font(.headline)
            Text(word.translation)
            if !word.note.isEmpty {
                Label(word.note, systemImage: "note.text")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if !word.context.isEmpty {
                Text(word.context)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A study-list word's details. The translation and note are editable and save automatically.
/// The context sentence links back to the place in the story where the word was saved.
private struct SavedWordDetail: View {
    @Bindable var word: SavedWord
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    private func story(_ id: UUID) -> Story? {
        let descriptor = FetchDescriptor<Story>(predicate: #Predicate { $0.id == id })
        return try? modelContext.fetch(descriptor).first
    }

    /// The story this word came from, if it still exists.
    private var sourceStory: Story? { word.storyID.flatMap(story) }

    /// Close the sheet and open the story where the word was saved.
    private func openSource(_ story: Story) {
        let location = SavedWordLocation.locate(word, in: story)
        dismiss()
        appState.openStory(id: story.id, at: location)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(word.term)
                            .font(.largeTitle.bold())
                            .textSelection(.enabled)
                        if let form = word.dictionaryForm {
                            Text("Dictionary form: \(form)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                // Context first, so its link back to the story is visible in the half-height sheet.
                if !word.context.isEmpty {
                    Section("Context") {
                        if let story = sourceStory {
                            Button { openSource(story) } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(SavedWordDisplay.highlightedContext(of: word.savedTerm))
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: "arrow.up.forward")
                                        .foregroundStyle(.tint)
                                        .accessibilityHidden(true)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens \(story.title) where you saved this word.")
                            .accessibilityIdentifier("contextLink")
                        } else {
                            Text(SavedWordDisplay.highlightedContext(of: word.savedTerm))
                                .textSelection(.enabled)
                        }
                    }
                }
                Section("Translation") {
                    TextField("Translation", text: $word.translation, axis: .vertical)
                        .accessibilityIdentifier("savedWordTranslation")
                }
                Section("Note") {
                    TextField("Add a note", text: $word.note, axis: .vertical)
                        .lineLimit(2...6)
                        .accessibilityIdentifier("savedWordNote")
                }
                Section {
                } footer: {
                    Text("Saved \(word.createdAt.formatted(date: .abbreviated, time: .shortened))")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Word Details")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                // In the toolbar so it's visible even when the sheet is half height.
                if let story = sourceStory {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Open Story", systemImage: "book") { openSource(story) }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #else
        .frame(minWidth: 360, idealWidth: 440, minHeight: 420, idealHeight: 520)
        #endif
    }
}
