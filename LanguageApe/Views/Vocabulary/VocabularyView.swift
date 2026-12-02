import SwiftData
import SwiftUI

/// Saved words for `appState.language`, newest first, searchable, deletable.
struct VocabularyView: View {
    @Environment(AppState.self) private var appState
    @State private var searchText = ""

    var body: some View {
        SavedWordList(language: appState.language, searchText: searchText)
            .id(appState.language)
            .navigationTitle("Saved Words")
            .searchable(text: $searchText, prompt: "Search words, translations or notes")
    }
}

private struct SavedWordList: View {
    let language: StudyLanguage
    let searchText: String
    @Query private var words: [SavedWord]
    @Environment(\.modelContext) private var modelContext
    @State private var selection: SavedWord.ID?
    @State private var detail: SavedWord?

    init(language: StudyLanguage, searchText: String) {
        self.language = language
        self.searchText = searchText
        let code = language.code
        _words = Query(
            filter: #Predicate<SavedWord> { $0.languageCode == code },
            sort: [SortDescriptor(\SavedWord.createdAt, order: .reverse)])
    }

    private var filtered: [SavedWord] {
        words.filter {
            SavedWordDisplay.matches(searchText, term: $0.term, translation: $0.translation, note: $0.note)
        }
    }

    var body: some View {
        Group {
            if words.isEmpty {
                ContentUnavailableView {
                    Label("No Saved Words", systemImage: "star")
                } description: {
                    Text("While reading, select a word or phrase and tap the star to save it here.")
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

/// A saved word's details. The translation and note are editable and save automatically.
private struct SavedWordDetail: View {
    @Bindable var word: SavedWord
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    private func storyExists(_ id: UUID) -> Bool {
        let descriptor = FetchDescriptor<Story>(predicate: #Predicate { $0.id == id })
        return ((try? modelContext.fetchCount(descriptor)) ?? 0) > 0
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
                Section("Translation") {
                    TextField("Translation", text: $word.translation, axis: .vertical)
                        .accessibilityIdentifier("savedWordTranslation")
                }
                Section("Note") {
                    TextField("Add a note", text: $word.note, axis: .vertical)
                        .lineLimit(2...6)
                        .accessibilityIdentifier("savedWordNote")
                }
                if !word.context.isEmpty {
                    Section("Context") {
                        Text(SavedWordDisplay.highlightedContext(of: word.savedTerm, language: word.language))
                            .textSelection(.enabled)
                    }
                }
                Section {
                } footer: {
                    Text("Saved \(word.createdAt.formatted(date: .abbreviated, time: .shortened))")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Saved Word")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                // In the toolbar so it's visible even when the sheet is half height.
                if let storyID = word.storyID, storyExists(storyID) {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Open Story", systemImage: "book") {
                            dismiss()
                            appState.openStory(id: storyID)
                        }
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
