import SwiftData
import SwiftUI

/// The Study List: saved words, newest first, searchable, deletable, split into the words still
/// being learned and the ones the learner knows (marked by hand, or learned in Anki).
struct VocabularyView: View {
    @State private var searchText = ""
    @SceneStorage("studyListFilter") private var filter = StudyListFilter.learning

    var body: some View {
        SavedWordList(searchText: searchText, filter: filter)
            .navigationTitle("Study List")
            .searchable(text: $searchText, prompt: "Search words, translations or notes")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Show", selection: $filter) {
                        ForEach(StudyListFilter.allCases) { filter in
                            Text(filter.displayName).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityIdentifier("studyListFilter")
                }
            }
    }
}

private struct SavedWordList: View {
    let searchText: String
    let filter: StudyListFilter
    /// Only Dutch words: libraries from when the app had several languages may hold others.
    @Query(filter: #Predicate<SavedWord> { $0.languageCode == "nl" },
           sort: [SortDescriptor(\SavedWord.createdAt, order: .reverse)])
    private var words: [SavedWord]
    @Environment(\.modelContext) private var modelContext
    @AppStorage(KnownWords.thresholdKey) private var knownThreshold = KnownWords.defaultThreshold
    @State private var selection: SavedWord.ID?
    @State private var detail: SavedWord?

    private var shown: [SavedWord] {
        words.filter { filter.includes(isKnown: $0.isKnown(thresholdDays: knownThreshold)) }
    }

    private var filtered: [SavedWord] {
        shown.filter {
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
            } else if shown.isEmpty {
                emptyFilter
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                List(selection: $selection) {
                    ForEach(filtered) { word in
                        Button { detail = word } label: {
                            SavedWordRow(word: word, isKnown: word.isKnown(thresholdDays: knownThreshold))
                        }
                        .buttonStyle(.plain)
                        .tag(word.id)
                        .contextMenu {
                            KnownButtons(word: word, threshold: knownThreshold)
                            Divider()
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

    @ViewBuilder private var emptyFilter: some View {
        switch filter {
        case .learning:
            ContentUnavailableView {
                Label("Nothing Left to Learn", systemImage: "checkmark.seal")
            } description: {
                Text("You know every word on your study list. Save new words while reading to keep going.")
            }
        case .known, .all:
            ContentUnavailableView {
                Label("No Known Words Yet", systemImage: "checkmark.seal")
            } description: {
                Text("Words move here when you mark them as known, or when Anki shows you've learned them.")
            }
        }
    }

    private func delete(_ word: SavedWord) {
        if selection == word.id { selection = nil }
        modelContext.delete(word)
    }
}

/// Mark as Known / Back to Learning, and Follow Anki when the learner's choice overrides Anki's.
private struct KnownButtons: View {
    let word: SavedWord
    let threshold: Int

    var body: some View {
        if word.isKnown(thresholdDays: threshold) {
            Button("Back to Learning", systemImage: "arrow.uturn.backward") { word.knownOverride = false }
        } else {
            Button("Mark as Known", systemImage: "checkmark.seal") { word.knownOverride = true }
        }
        if word.knownOverride != nil, word.ankiIntervalDays != nil {
            Button("Follow Anki", systemImage: "arrow.triangle.2.circlepath") { word.knownOverride = nil }
        }
    }
}

private struct SavedWordRow: View {
    let word: SavedWord
    let isKnown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(word.term).font(.headline)
                Spacer(minLength: 8)
                StudyBadge(isKnown: isKnown, intervalDays: word.ankiIntervalDays)
            }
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

/// "Known", or Anki's current interval ("12 d") for a word still being learned there.
private struct StudyBadge: View {
    let isKnown: Bool
    let intervalDays: Int?

    var body: some View {
        if isKnown {
            Label("Known", systemImage: "checkmark.seal.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)
                .accessibilityIdentifier("knownBadge")
        } else if let intervalDays, intervalDays > 0 {
            Text("\(intervalDays) d")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("Anki interval \(intervalDays) days")
        }
    }
}

/// A study-list word's details. The translation and note are editable and save automatically.
/// The context sentence links back to the place in the story where the word was saved.
private struct SavedWordDetail: View {
    @Bindable var word: SavedWord
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @AppStorage(KnownWords.thresholdKey) private var knownThreshold = KnownWords.defaultThreshold

    private var isKnown: Bool { word.isKnown(thresholdDays: knownThreshold) }

    /// "Reviewing every 12 days", or "Not reviewed yet".
    private var ankiProgress: String {
        guard let days = word.ankiIntervalDays, days > 0 else { return "Not reviewed yet" }
        return days == 1 ? "Reviewing daily" : "Reviewing every \(days) days"
    }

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
                    LabeledContent("Status") {
                        Text(isKnown ? "Known" : "Learning")
                            .accessibilityIdentifier("savedWordStatus")
                    }
                    if !word.ankiSnapshot.isEmpty {
                        LabeledContent("Anki") {
                            Text(ankiProgress)
                        }
                    }
                    KnownButtons(word: word, threshold: knownThreshold)
                } header: {
                    Text("Progress")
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
