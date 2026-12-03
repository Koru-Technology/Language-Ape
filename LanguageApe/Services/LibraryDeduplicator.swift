import CoreData
import Foundation
import SwiftData

/// Merges Study List words saved more than once. `SavedWord.key` can't be `.unique` under iCloud sync,
/// so the same word saved on two devices arrives as two rows.
///
/// The survivor is chosen the same way on every device (earliest `createdAt`, then `id`), so two
/// devices merging at once keep the same row and delete the same extras.
enum LibraryDeduplicator {
    /// Merge duplicates and save. Returns how many rows were removed.
    @discardableResult
    static func mergeDuplicateWords(in context: ModelContext) -> Int {
        guard let words = try? context.fetch(FetchDescriptor<SavedWord>()) else { return 0 }
        var removed = 0
        for group in Dictionary(grouping: words, by: \.key).values where group.count > 1 {
            let ordered = group.sorted(by: isPreferred)
            let survivor = ordered[0]
            for extra in ordered.dropFirst() {
                fill(survivor, from: extra)
                context.delete(extra)
                removed += 1
            }
        }
        if removed > 0 { try? context.save() }
        return removed
    }

    static func isPreferred(_ a: SavedWord, over b: SavedWord) -> Bool {
        a.createdAt != b.createdAt ? a.createdAt < b.createdAt : a.id.uuidString < b.id.uuidString
    }

    /// Keep the survivor's values; take the other's only where the survivor has none.
    private static func fill(_ survivor: SavedWord, from other: SavedWord) {
        if survivor.translation.isEmpty { survivor.translation = other.translation }
        if survivor.note.isEmpty { survivor.note = other.note }
        if survivor.lemma.isEmpty { survivor.lemma = other.lemma }
        if survivor.context.isEmpty { survivor.context = other.context }
        if survivor.storyID == nil { survivor.storyID = other.storyID }
        if survivor.pageIndex == nil {
            survivor.pageIndex = other.pageIndex
            survivor.paragraphIndex = other.paragraphIndex
        }
        if survivor.knownOverride == nil { survivor.knownOverride = other.knownOverride }
        if survivor.ankiIntervalDays == nil { survivor.ankiIntervalDays = other.ankiIntervalDays }
        // Not `ankiSnapshot`: the other word's Anki note still names the other word's id. `AnkiSync`
        // adopts that note for the survivor by term (see `AnkiSyncPlanner`).
    }
}

/// Keeps the synced library tidy: merges duplicate words and removes photos of deleted pages, at
/// launch and whenever iCloud brings in changes.
@MainActor
final class LibraryMaintenance {
    private let container: ModelContainer
    private let images: PageImageStore
    private var observer: (any NSObjectProtocol)?
    private var pending: Task<Void, Never>?

    init(container: ModelContainer, images: PageImageStore = .shared) {
        self.container = container
        self.images = images
    }

    func start() {
        run()
        observer = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRun() }
        }
    }

    /// Remote changes arrive in bursts; wait for them to settle.
    func scheduleRun() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.run()
        }
    }

    func run() {
        let context = container.mainContext
        LibraryDeduplicator.mergeDuplicateWords(in: context)
        if let pages = try? context.fetch(FetchDescriptor<StoryPage>()) {
            images.removeOrphans(keeping: Set(pages.map(\.id)))
        }
    }
}
