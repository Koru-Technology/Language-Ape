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
            .searchable(text: $searchText, prompt: "Search words or translations")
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
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return words }
        return words.filter {
            $0.term.localizedCaseInsensitiveContains(query)
                || $0.translation.localizedCaseInsensitiveContains(query)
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

private struct SavedWordDetail: View {
    let word: SavedWord
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    private func storyExists(_ id: UUID) -> Bool {
        let descriptor = FetchDescriptor<Story>(predicate: #Predicate { $0.id == id })
        return ((try? modelContext.fetchCount(descriptor)) ?? 0) > 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(word.term)
                    .font(.largeTitle.bold())
                    .textSelection(.enabled)
                Text(word.translation)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if !word.context.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Context").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(word.context).textSelection(.enabled)
                }
            }
            Text("Saved \(word.createdAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
            HStack {
                if let storyID = word.storyID, storyExists(storyID) {
                    Button("Open Story", systemImage: "book") {
                        dismiss()
                        appState.openStory(id: storyID)
                    }
                }
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(minWidth: 320, idealWidth: 400, maxWidth: 520, alignment: .leading)
        #if os(iOS)
        .presentationDetents([.medium])
        #endif
    }
}
