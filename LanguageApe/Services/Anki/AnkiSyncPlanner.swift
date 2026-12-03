import Foundation

/// A Study List word as the planner sees it.
struct AnkiLocalWord: Equatable, Sendable {
    let id: UUID
    let key: String
    /// The app's current values (plain text).
    let fields: AnkiNoteFormat.Fields
    /// What both sides last agreed on; nil when the word has never been synced.
    let snapshot: AnkiNoteFormat.Fields?
    let intervalDays: Int?
}

/// A note of the app's note type, as read from Anki.
struct AnkiRemoteNote: Equatable, Sendable {
    let noteID: Int
    /// Plain text (`AnkiNoteFormat.fields(fromHTML:)`).
    let fields: AnkiNoteFormat.Fields
    let tags: [String]
    let cardIDs: [Int]
    /// The longest interval among the note's cards, in days; nil when it has none.
    let intervalDays: Int?

    var idText: String { fields[.id] ?? "" }
    var linkedID: UUID? { UUID(uuidString: idText) }
    /// Anki tags are case-insensitive.
    var isRemoved: Bool { tags.contains { $0.caseInsensitiveCompare(AnkiNoteFormat.removedTag) == .orderedSame } }
    var key: String { SavedWord.makeKey(term: fields[.term] ?? "") }
    var hasTerm: Bool { !SavedWord.normalize(fields[.term] ?? "").isEmpty }
}

/// What to do for one word: add its note, or bring it and its note into agreement.
struct AnkiWordUpdate: Equatable, Sendable {
    let wordID: UUID
    /// The note to update; nil to add a new one.
    let noteID: Int?
    /// Fields to write to Anki (every field when adding).
    let push: AnkiNoteFormat.Fields
    /// Two-way fields to set on the word.
    let pull: AnkiNoteFormat.Fields
    /// The new `ankiSnapshot`.
    let snapshot: AnkiNoteFormat.Fields
    let intervalDays: Int?
    /// The note was retired (suspended, tagged removed) and the word is back: unsuspend and untag it.
    let revive: Bool
    /// Whether anything changes, on either side.
    let hasChanges: Bool
}

/// Everything one sync will do.
struct AnkiSyncPlan: Equatable, Sendable {
    var updates: [AnkiWordUpdate] = []
    /// Notes made in Anki, to add to the Study List.
    var imports: [AnkiRemoteNote] = []
    /// Words whose notes were deleted in Anki, to delete from the Study List.
    var deletedInAnki: [UUID] = []
    /// Notes whose words were deleted from the Study List (or merged away, or duplicated), to
    /// suspend and tag `AnkiNoteFormat.removedTag`.
    var retire: [AnkiRemoteNote] = []
    /// More deletions than a learner plausibly made: hold off until they confirm (`AnkiSyncPlanner.deletionLimit`).
    var needsConfirmation = false

    /// Nothing to do: the two sides agree.
    var isEmpty: Bool {
        imports.isEmpty && deletedInAnki.isEmpty && retire.isEmpty && !updates.contains(where: \.hasChanges)
    }
}

/// Works out how to bring the Study List and the Anki notes into agreement. Pure: `AnkiSync` reads
/// both sides, asks for a plan, and applies it.
///
/// Notes and words find each other by the note's `LanguageApeID` field (`SavedWord.id`).
/// - Linked: each field is merged three ways against the snapshot. A change on one side is copied to
///   the other; when both sides changed a field, the app wins. Only Translation and Note flow back
///   into the app; the other fields are the app's, but a learner's edit to one in Anki is kept until
///   the app's value changes.
/// - A word without a note: if it has never been synced, it first adopts an unlinked note for the
///   same term (one whose word was deleted, merged away by `LibraryDeduplicator`, or made in Anki),
///   keeping its review history; otherwise a note is added. If it was synced, its note was deleted
///   in Anki, so the word is deleted too.
/// - A note without a word: made in Anki (empty id) → imported; its word deleted from the Study
///   List → retired; already retired → left alone.
enum AnkiSyncPlanner {
    /// - Parameter noteTypeIsNew: the note type didn't exist before this sync (first sync, or the
    ///   learner deleted or renamed it). Missing notes then don't mean deletions.
    static func plan(local: [AnkiLocalWord], remote: [AnkiRemoteNote], noteTypeIsNew: Bool) -> AnkiSyncPlan {
        var plan = AnkiSyncPlan()
        let localIDs = Set(local.map(\.id))

        // Notes linked to a word; a second note for the same word (two Macs adding it at once) is retired.
        var linked: [UUID: AnkiRemoteNote] = [:]
        var unclaimed: [AnkiRemoteNote] = []
        for note in remote.sorted(by: { $0.noteID < $1.noteID }) {
            if let id = note.linkedID, localIDs.contains(id) {
                if linked[id] == nil {
                    linked[id] = note
                } else if !note.isRemoved {
                    plan.retire.append(note)
                }
            } else {
                unclaimed.append(note)
            }
        }

        var adopted = Set<Int>()
        for word in local.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            if let note = linked[word.id] {
                plan.updates.append(reconcile(word, with: note))
            } else if let note = adoptableNote(for: word, in: unclaimed, excluding: adopted) {
                adopted.insert(note.noteID)
                plan.updates.append(reconcile(word, with: note))
            } else if word.snapshot == nil || noteTypeIsNew {
                plan.updates.append(add(word))
            } else {
                plan.deletedInAnki.append(word.id)
            }
        }

        let localKeys = Set(local.map(\.key))
        var importedKeys = Set<String>()
        for note in unclaimed where !adopted.contains(note.noteID) && !note.isRemoved {
            if note.idText.isEmpty {
                guard note.hasTerm, !localKeys.contains(note.key), importedKeys.insert(note.key).inserted
                else { continue }   // same term as a word that already has its own note: leave it alone
                plan.imports.append(note)
            } else {
                plan.retire.append(note)
            }
        }

        plan.needsConfirmation = exceedsDeletionLimit(plan.deletedInAnki.count, of: local.count)
            || exceedsDeletionLimit(plan.retire.count, of: remote.count)
        return plan
    }

    /// An unlinked note for the word's term. A never-synced word takes any (preferring live notes
    /// over retired ones); a synced word whose note is gone only takes one made in Anki.
    private static func adoptableNote(for word: AnkiLocalWord, in notes: [AnkiRemoteNote],
                                      excluding adopted: Set<Int>) -> AnkiRemoteNote? {
        let candidates = notes.filter { note in
            !adopted.contains(note.noteID) && note.key == word.key
                && (word.snapshot == nil || note.idText.isEmpty)
        }
        return candidates.first { !$0.isRemoved } ?? candidates.first
    }

    /// Deleting more than this many of `total` needs the learner's confirmation: an empty library
    /// (iCloud not downloaded yet) or a renamed note type shouldn't wipe out the other side.
    static func exceedsDeletionLimit(_ count: Int, of total: Int) -> Bool {
        count > max(5, total / 5)
    }

    /// A word and its note brought into agreement.
    static func reconcile(_ word: AnkiLocalWord, with note: AnkiRemoteNote) -> AnkiWordUpdate {
        var push = AnkiNoteFormat.Fields()
        var pull = AnkiNoteFormat.Fields()
        var snapshot = AnkiNoteFormat.Fields()
        for field in AnkiNoteFormat.Field.allCases {
            let local = word.fields[field] ?? ""
            let remote = note.fields[field] ?? ""
            if field == .id {
                if remote != local { push[field] = local }
                snapshot[field] = local
                continue
            }
            let merged = merge(local: local, remote: remote, base: word.snapshot?[field])
            if merged != remote { push[field] = merged }
            if field.isTwoWay {
                if merged != local { pull[field] = merged }
                snapshot[field] = merged
            } else {
                // The app's own value, so a later change in the app is noticed and sent.
                snapshot[field] = local
            }
        }
        let revive = note.isRemoved
        let hasChanges = !push.isEmpty || !pull.isEmpty || revive || snapshot != word.snapshot
            || note.intervalDays != word.intervalDays
        return AnkiWordUpdate(wordID: word.id, noteID: note.noteID, push: push, pull: pull, snapshot: snapshot,
                              intervalDays: note.intervalDays, revive: revive, hasChanges: hasChanges)
    }

    /// A new note for the word. A new note's cards haven't been reviewed: interval 0.
    static func add(_ word: AnkiLocalWord) -> AnkiWordUpdate {
        AnkiWordUpdate(wordID: word.id, noteID: nil, push: word.fields, pull: [:], snapshot: word.fields,
                       intervalDays: 0, revive: false, hasChanges: true)
    }

    /// One field merged three ways. Without a base (never synced), a value beats an empty one and
    /// otherwise the app wins; with one, the side that changed wins, and the app wins if both did.
    static func merge(local: String, remote: String, base: String?) -> String {
        if local == remote { return local }
        guard let base else { return local.isEmpty ? remote : local }
        return local == base ? remote : local
    }
}
