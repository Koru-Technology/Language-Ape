import Foundation
import Observation
import Security
import SwiftData
#if os(macOS)
import AppKit
#endif

/// Anki sync's settings. Per device (Anki sync runs on a Mac), in UserDefaults; the AnkiConnect API
/// key is in the Keychain (`AnkiAPIKey`).
struct AnkiSettings: Equatable, Sendable {
    enum Key {
        static let enabled = "anki.enabled"
        static let deck = "anki.deck"
        static let productionCards = "anki.productionCards"
        static let syncsWithAnkiWeb = "anki.syncsWithAnkiWeb"
        static let address = "anki.address"
    }

    static let defaultDeck = "Language Ape"

    var isEnabled = false
    var deckName = Self.defaultDeck
    /// Also make an English → Dutch card for each word (see `AnkiNoteFormat.Field.reverse`).
    var wantsProductionCards = false
    /// Ask Anki to sync with AnkiWeb before and after, so reviews from AnkiMobile come in and new
    /// cards go out.
    var syncsWithAnkiWeb = true
    var address = AnkiConnectClient.defaultAddress

    init() {}

    init(defaults: UserDefaults) {
        isEnabled = defaults.bool(forKey: Key.enabled)
        if let deck = defaults.string(forKey: Key.deck)?.trimmingCharacters(in: .whitespaces), !deck.isEmpty {
            deckName = deck
        }
        wantsProductionCards = defaults.bool(forKey: Key.productionCards)
        syncsWithAnkiWeb = defaults.object(forKey: Key.syncsWithAnkiWeb) as? Bool ?? true
        if let address = defaults.string(forKey: Key.address)?.trimmingCharacters(in: .whitespaces), !address.isEmpty {
            self.address = address
        }
    }
}

/// The optional AnkiConnect API key (AnkiConnect's `apiKey` setting), kept in the Keychain.
enum AnkiAPIKey {
    private static let service = "technology.koru.language-ape.ankiconnect"

    static func load() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(query as CFDictionary)
        guard !key.isEmpty else { return }
        var item = query
        item[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(item as CFDictionary, nil)
    }
}

/// Keeps the Study List and an Anki deck in agreement through AnkiConnect, on the Mac.
///
/// Each sync: check AnkiConnect → (AnkiWeb sync) → make sure the deck and note type exist → read
/// every note of the note type → `AnkiSyncPlanner` → apply the plan to Anki, then to the library →
/// (AnkiWeb sync). Words saved on an iPhone reach it through iCloud; review progress comes back
/// the same way (`SavedWord.ankiIntervalDays`).
@MainActor
@Observable
final class AnkiSync {
    enum State: Equatable {
        case idle
        case syncing
        case synced(Summary)
        /// The plan deletes more than `AnkiSyncPlanner.exceedsDeletionLimit` allows. Nothing was
        /// changed; `sync(confirmingDeletions: true)` goes ahead.
        case needsConfirmation(deletingWords: Int, removingNotes: Int)
        case failed(AnkiSyncError)
    }

    struct Summary: Equatable {
        var addedToAnki = 0
        var updatedInAnki = 0
        var updatedHere = 0
        var importedFromAnki = 0
        var deletedHere = 0
        var removedFromAnki = 0
        var failures: [String] = []
        var date = Date.now

        var changeCount: Int {
            addedToAnki + updatedInAnki + updatedHere + importedFromAnki + deletedHere + removedFromAnki
        }
    }

    private(set) var state = State.idle
    var isSyncing: Bool { state == .syncing }

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let makeClient: (AnkiSettings) -> any AnkiClient
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var scheduledDeadline: ContinuousClock.Instant?
    @ObservationIgnored private var rerunRequested = false
    @ObservationIgnored private var periodic: Task<Void, Never>?

    init(container: ModelContainer, defaults: UserDefaults = .standard,
         makeClient: @escaping (AnkiSettings) -> any AnkiClient = { settings in
             AnkiConnectClient(address: settings.address, apiKey: AnkiAPIKey.load())
         }) {
        self.container = container
        self.defaults = defaults
        self.makeClient = makeClient
    }

    var settings: AnkiSettings { AnkiSettings(defaults: defaults) }

    // MARK: - Automatic syncing

    /// Sync shortly after launch, when the app becomes active, after Study List changes (here or
    /// from iCloud), and every 15 minutes. Each run checks that Anki sync is on; when Anki isn't
    /// open it just records that.
    func start() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] note in
            guard Self.touchesSavedWords(note) else { return }
            MainActor.assumeIsolated { self?.schedule(after: .seconds(10)) }
        })
        observers.append(center.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule(after: .seconds(30)) }
        })
        #if os(macOS)
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule(after: .seconds(2)) }
        })
        #endif
        periodic = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15 * 60))
                self?.schedule(after: .zero)
            }
        }
        schedule(after: .seconds(3))
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        scheduled?.cancel()
        scheduled = nil
        scheduledDeadline = nil
        periodic?.cancel()
    }

    /// Sync after `delay`, unless a sync is already scheduled to run sooner. Changes arrive in
    /// bursts (iCloud posts many at launch), and a burst mustn't keep postponing a sync that's due.
    func schedule(after delay: Duration) {
        let deadline = ContinuousClock.now + delay
        if let scheduledDeadline, scheduledDeadline <= deadline, scheduled != nil { return }
        scheduled?.cancel()
        scheduledDeadline = deadline
        scheduled = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            self.scheduled = nil
            self.scheduledDeadline = nil
            guard self.settings.isEnabled else { return }
            // Never confirms deletions (the learner does that in Settings), but plans afresh, so a
            // warning clears itself once, say, iCloud has finished downloading the library.
            await self.sync()
        }
    }

    nonisolated private static func touchesSavedWords(_ notification: Notification) -> Bool {
        (notification.userInfo ?? [:]).values.contains { value in
            (value as? [PersistentIdentifier])?.contains { $0.entityName == "SavedWord" } ?? false
        }
    }

    // MARK: - Syncing

    /// One sync. If one is already running, another runs once it's done (the request may be for
    /// changes it didn't see).
    func sync(confirmingDeletions: Bool = false) async {
        guard !isSyncing else {
            rerunRequested = true
            return
        }
        defer {
            if rerunRequested {
                rerunRequested = false
                schedule(after: .seconds(1))
            }
        }
        state = .syncing
        do {
            state = try await run(confirmingDeletions: confirmingDeletions)
        } catch let error as AnkiSyncError {
            state = .failed(error)
        } catch {
            state = .failed(.other(error.localizedDescription))
        }
    }

    private func run(confirmingDeletions: Bool) async throws -> State {
        let settings = settings
        let client = makeClient(settings)
        let context = container.mainContext

        let version = try await client.version()
        guard version >= AnkiConnectClient.apiVersion else { throw AnkiSyncError.outdated(version: version) }
        if settings.syncsWithAnkiWeb { try? await client.syncWithAnkiWeb() }

        let noteTypeIsNew = try await prepareCollection(client, deck: settings.deckName)
        let remote = try await readNotes(client)

        LibraryDeduplicator.mergeDuplicateWords(in: context)
        let words = try context.fetch(FetchDescriptor<SavedWord>(predicate: #Predicate { $0.languageCode == "nl" }))
        let storyTitles = try storyTitles(in: context)
        let local = words.map { Self.localWord($0, storyTitles: storyTitles, settings: settings) }

        let plan = AnkiSyncPlanner.plan(local: local, remote: remote, noteTypeIsNew: noteTypeIsNew)
        if plan.needsConfirmation && !confirmingDeletions {
            return .needsConfirmation(deletingWords: plan.deletedInAnki.count, removingNotes: plan.retire.count)
        }

        var summary = Summary()
        defer { if context.hasChanges { try? context.save() } }
        try await apply(plan, words: words, local: local, remote: remote, storyTitles: storyTitles,
                        settings: settings, client: client, context: context, summary: &summary)
        if context.hasChanges { try context.save() }
        if settings.syncsWithAnkiWeb && summary.changeCount > 0 { try? await client.syncWithAnkiWeb() }
        summary.date = .now
        return .synced(summary)
    }

    /// Creates the deck and note type when missing, adds fields a newer version introduced, and
    /// upgrades card templates the learner hasn't edited (`AnkiNoteFormat.shouldUpgradeTemplates`).
    /// Returns whether the note type had to be created.
    private func prepareCollection(_ client: any AnkiClient, deck: String) async throws -> Bool {
        let decks = try await client.deckNames()
        if !decks.contains(deck) {
            try await client.createDeck(deck)
        }
        let name = AnkiNoteFormat.noteTypeName
        let fieldNames = AnkiNoteFormat.Field.allCases.map(\.rawValue)
        guard try await client.modelNames().contains(name) else {
            try await client.createModel(name: name, fields: fieldNames, css: AnkiNoteFormat.css,
                                         templates: AnkiNoteFormat.cardTemplates)
            return true
        }
        let existing = try await client.modelFieldNames(name)
        for (index, field) in fieldNames.enumerated() where !existing.contains(field) {
            try await client.addModelField(modelName: name, fieldName: field, index: index)
        }
        if AnkiNoteFormat.shouldUpgradeTemplates(try await client.modelTemplates(name)) {
            try await client.updateModelTemplates(name, templates: AnkiNoteFormat.cardTemplates)
        }
        return false
    }

    private func readNotes(_ client: any AnkiClient) async throws -> [AnkiRemoteNote] {
        let noteIDs = try await client.findNotes(query: AnkiNoteFormat.searchQuery)
        var notes: [AnkiNoteInfo] = []
        for chunk in noteIDs.chunked(500) { notes += try await client.notesInfo(Array(chunk)) }
        notes = notes.filter { $0.modelName == AnkiNoteFormat.noteTypeName }
        var cards: [AnkiCardInfo] = []
        for chunk in notes.flatMap(\.cardIDs).chunked(500) { cards += try await client.cardsInfo(Array(chunk)) }
        let intervals = Dictionary(grouping: cards, by: \.noteID)
            .mapValues { $0.map { max($0.interval, 0) }.max() ?? 0 }
        return notes.map { note in
            AnkiRemoteNote(noteID: note.noteID, fields: AnkiNoteFormat.fields(fromHTML: note.fields),
                           tags: note.tags, cardIDs: note.cardIDs, intervalDays: intervals[note.noteID])
        }
    }

    private func storyTitles(in context: ModelContext) throws -> [UUID: String] {
        let stories = try context.fetch(FetchDescriptor<Story>())
        return Dictionary(stories.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
    }

    static func localWord(_ word: SavedWord, storyTitles: [UUID: String], settings: AnkiSettings) -> AnkiLocalWord {
        AnkiLocalWord(
            id: word.id, key: word.key,
            fields: AnkiNoteFormat.fields(term: word.term, translation: word.translation,
                                          dictionaryForm: word.dictionaryForm, context: word.context,
                                          note: word.note, storyTitle: word.storyID.flatMap { storyTitles[$0] },
                                          wantsReverse: settings.wantsProductionCards, id: word.id),
            snapshot: AnkiNoteFormat.decodeSnapshot(word.ankiSnapshot),
            intervalDays: word.ankiIntervalDays)
    }

    private func apply(_ plan: AnkiSyncPlan, words: [SavedWord], local: [AnkiLocalWord], remote: [AnkiRemoteNote],
                       storyTitles: [UUID: String], settings: AnkiSettings, client: any AnkiClient,
                       context: ModelContext, summary: inout Summary) async throws {
        let wordsByID = Dictionary(words.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let plannedByID = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let cardsByNote = Dictionary(remote.map { ($0.noteID, $0.cardIDs) }, uniquingKeysWith: { first, _ in first })

        for update in plan.updates where update.hasChanges {
            // The learner can delete words while this waits on Anki; a deleted model mustn't be read.
            guard let word = wordsByID[update.wordID], !word.isDeleted, word.modelContext != nil,
                  let planned = plannedByID[update.wordID] else { continue }
            do {
                try await applyRemote(update, word: word, settings: settings, client: client,
                                      cards: update.noteID.flatMap { cardsByNote[$0] } ?? [], summary: &summary)
            } catch let error as AnkiSyncError where error != .notRunning {
                summary.failures.append("\(word.term): \(error.message)")
                continue
            }
            // The learner may have edited the word while Anki was busy; the next sync merges that.
            guard !word.isDeleted, word.modelContext != nil,
                  Self.localWord(word, storyTitles: storyTitles, settings: settings).fields == planned.fields
            else { continue }
            applyLocal(update, to: word, summary: &summary)
        }

        if !plan.retire.isEmpty {
            try await client.suspend(cards: plan.retire.flatMap(\.cardIDs))
            try await client.addTags(notes: plan.retire.map(\.noteID), tags: [AnkiNoteFormat.removedTag])
            summary.removedFromAnki = plan.retire.count
        }

        for id in plan.deletedInAnki {
            guard let word = wordsByID[id], !word.isDeleted, word.modelContext != nil else { continue }
            context.delete(word)
            summary.deletedHere += 1
        }

        for note in plan.imports {
            let word = SavedWord.upsert(term: note.fields[.term] ?? "", translation: note.fields[.translation] ?? "",
                                        context: note.fields[.context] ?? "", storyID: nil, in: context)
            word.note = note.fields[.note] ?? ""
            let update = AnkiSyncPlanner.reconcile(
                Self.localWord(word, storyTitles: storyTitles, settings: settings), with: note)
            do {
                try await applyRemote(update, word: word, settings: settings, client: client, cards: note.cardIDs,
                                      summary: &summary, counts: false)
            } catch let error as AnkiSyncError where error != .notRunning {
                // Without its id the note would be imported again next time.
                context.delete(word)
                summary.failures.append("\(note.fields[.term] ?? ""): \(error.message)")
                continue
            }
            applyLocal(update, to: word, summary: &summary, counts: false)
            summary.importedFromAnki += 1
        }
    }

    private func applyRemote(_ update: AnkiWordUpdate, word: SavedWord, settings: AnkiSettings,
                             client: any AnkiClient, cards: [Int], summary: inout Summary,
                             counts: Bool = true) async throws {
        let html = AnkiNoteFormat.html(for: update.push, savedTerm: word.savedTerm)
        guard let noteID = update.noteID else {
            _ = try await client.addNote(deck: settings.deckName, modelName: AnkiNoteFormat.noteTypeName,
                                         fields: html, tags: [AnkiNoteFormat.tag])
            if counts { summary.addedToAnki += 1 }
            return
        }
        if !update.push.isEmpty {
            try await client.updateNoteFields(noteID, fields: html)
            if counts { summary.updatedInAnki += 1 }
        }
        if update.revive {
            try await client.unsuspend(cards: cards)
            try await client.removeTags(notes: [noteID], tags: [AnkiNoteFormat.removedTag])
        }
    }

    private func applyLocal(_ update: AnkiWordUpdate, to word: SavedWord, summary: inout Summary, counts: Bool = true) {
        if let translation = update.pull[.translation], translation != word.translation { word.translation = translation }
        if let note = update.pull[.note], note != word.note { word.note = note }
        if counts && !update.pull.isEmpty { summary.updatedHere += 1 }
        let snapshot = AnkiNoteFormat.encodeSnapshot(update.snapshot)
        if word.ankiSnapshot != snapshot { word.ankiSnapshot = snapshot }
        if word.ankiIntervalDays != update.intervalDays { word.ankiIntervalDays = update.intervalDays }
    }
}

private extension Array {
    func chunked(_ size: Int) -> [ArraySlice<Element>] {
        stride(from: 0, to: count, by: size).map { self[$0..<Swift.min($0 + size, count)] }
    }
}
