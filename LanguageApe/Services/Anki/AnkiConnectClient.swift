import Foundation

/// A note as AnkiConnect's `notesInfo` returns it.
struct AnkiNoteInfo: Equatable, Sendable {
    let noteID: Int
    let modelName: String
    /// Field values (HTML) by field name.
    let fields: [String: String]
    let tags: [String]
    let cardIDs: [Int]
}

/// A card as AnkiConnect's `cardsInfo` returns it.
struct AnkiCardInfo: Equatable, Sendable {
    let cardID: Int
    let noteID: Int
    /// Days for review cards; 0 for new cards; negative (seconds) for cards still in learning.
    let interval: Int
    /// -1 when suspended.
    let queue: Int
}

/// The AnkiConnect actions `AnkiSync` uses. `AnkiConnectClient` talks to the real add-on; tests use a fake.
protocol AnkiClient: AnyObject {
    /// AnkiConnect's API version.
    func version() async throws -> Int
    /// Sync Anki with AnkiWeb, as the Sync button in Anki does.
    func syncWithAnkiWeb() async throws
    func deckNames() async throws -> [String]
    func createDeck(_ name: String) async throws
    func modelNames() async throws -> [String]
    func modelFieldNames(_ modelName: String) async throws -> [String]
    func createModel(name: String, fields: [String], css: String, templates: [AnkiNoteFormat.CardTemplate]) async throws
    func addModelField(modelName: String, fieldName: String, index: Int) async throws
    func modelTemplates(_ modelName: String) async throws -> [AnkiNoteFormat.CardTemplate]
    /// Replaces the front and back of the named templates.
    func updateModelTemplates(_ modelName: String, templates: [AnkiNoteFormat.CardTemplate]) async throws
    func findNotes(query: String) async throws -> [Int]
    func notesInfo(_ noteIDs: [Int]) async throws -> [AnkiNoteInfo]
    func cardsInfo(_ cardIDs: [Int]) async throws -> [AnkiCardInfo]
    /// Returns the new note's id.
    func addNote(deck: String, modelName: String, fields: [String: String], tags: [String]) async throws -> Int
    func updateNoteFields(_ noteID: Int, fields: [String: String]) async throws
    func suspend(cards: [Int]) async throws
    func unsuspend(cards: [Int]) async throws
    func addTags(notes: [Int], tags: [String]) async throws
    func removeTags(notes: [Int], tags: [String]) async throws
}

/// Why Anki sync couldn't run.
enum AnkiSyncError: Error, Equatable, Sendable {
    /// Nothing answered at the AnkiConnect address: Anki isn't open, or AnkiConnect isn't installed.
    case notRunning
    /// AnkiConnect is older than API version 6.
    case outdated(version: Int)
    /// AnkiConnect asks for an API key and the one in Settings is missing or wrong.
    case unauthorized
    /// AnkiConnect or Anki reported an error.
    case anki(String)
    case other(String)

    var message: String {
        switch self {
        case .notRunning: "Anki isn't open, or AnkiConnect isn't installed."
        case .outdated(let version): "AnkiConnect is out of date (version \(version)). Update it in Anki › Tools › Add-ons."
        case .unauthorized: "AnkiConnect needs the API key set in its configuration."
        case .anki(let message): "Anki: \(message)"
        case .other(let message): message
        }
    }
}

/// Talks to AnkiConnect (https://foosoft.net/projects/anki-connect/), the Anki desktop add-on
/// that serves Anki's collection as JSON over HTTP, by default on 127.0.0.1:8765.
final class AnkiConnectClient: AnkiClient {
    static let defaultAddress = "http://127.0.0.1:8765"
    static let apiVersion = 6

    private let url: URL
    private let apiKey: String?
    private let session: URLSession

    init(address: String = defaultAddress, apiKey: String? = nil, session: URLSession? = nil) {
        url = URL(string: address) ?? URL(string: Self.defaultAddress)!
        self.apiKey = apiKey?.isEmpty == false ? apiKey : nil
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 15
            // AnkiWeb sync can take a while on a big collection.
            configuration.timeoutIntervalForResource = 120
            self.session = URLSession(configuration: configuration)
        }
    }

    // MARK: - Actions

    func version() async throws -> Int {
        try await invoke("version") as? Int ?? 0
    }

    func syncWithAnkiWeb() async throws {
        _ = try await invoke("sync")
    }

    func deckNames() async throws -> [String] {
        try await invoke("deckNames") as? [String] ?? []
    }

    func createDeck(_ name: String) async throws {
        _ = try await invoke("createDeck", ["deck": name])
    }

    func modelNames() async throws -> [String] {
        try await invoke("modelNames") as? [String] ?? []
    }

    func modelFieldNames(_ modelName: String) async throws -> [String] {
        try await invoke("modelFieldNames", ["modelName": modelName]) as? [String] ?? []
    }

    func createModel(name: String, fields: [String], css: String, templates: [AnkiNoteFormat.CardTemplate]) async throws {
        _ = try await invoke("createModel", [
            "modelName": name,
            "inOrderFields": fields,
            "css": css,
            "isCloze": false,
            "cardTemplates": templates.map { ["Name": $0.name, "Front": $0.front, "Back": $0.back] },
        ])
    }

    func addModelField(modelName: String, fieldName: String, index: Int) async throws {
        _ = try await invoke("modelFieldAdd", ["modelName": modelName, "fieldName": fieldName, "index": index])
    }

    func modelTemplates(_ modelName: String) async throws -> [AnkiNoteFormat.CardTemplate] {
        let result = try await invoke("modelTemplates", ["modelName": modelName]) as? [String: [String: String]] ?? [:]
        return result.map { name, sides in
            AnkiNoteFormat.CardTemplate(name: name, front: sides["Front"] ?? "", back: sides["Back"] ?? "")
        }
    }

    func updateModelTemplates(_ modelName: String, templates: [AnkiNoteFormat.CardTemplate]) async throws {
        let sides = Dictionary(uniqueKeysWithValues: templates.map { ($0.name, ["Front": $0.front, "Back": $0.back]) })
        _ = try await invoke("updateModelTemplates", ["model": ["name": modelName, "templates": sides] as [String: Any]])
    }

    func findNotes(query: String) async throws -> [Int] {
        try await invoke("findNotes", ["query": query]) as? [Int] ?? []
    }

    func notesInfo(_ noteIDs: [Int]) async throws -> [AnkiNoteInfo] {
        guard !noteIDs.isEmpty else { return [] }
        let result = try await invoke("notesInfo", ["notes": noteIDs]) as? [[String: Any]] ?? []
        return result.compactMap { note in
            guard let id = note["noteId"] as? Int else { return nil }
            let fields = (note["fields"] as? [String: [String: Any]] ?? [:])
                .compactMapValues { $0["value"] as? String }
            return AnkiNoteInfo(noteID: id, modelName: note["modelName"] as? String ?? "", fields: fields,
                                tags: note["tags"] as? [String] ?? [], cardIDs: note["cards"] as? [Int] ?? [])
        }
    }

    func cardsInfo(_ cardIDs: [Int]) async throws -> [AnkiCardInfo] {
        guard !cardIDs.isEmpty else { return [] }
        let result = try await invoke("cardsInfo", ["cards": cardIDs]) as? [[String: Any]] ?? []
        return result.compactMap { card in
            guard let id = card["cardId"] as? Int, let note = card["note"] as? Int else { return nil }
            return AnkiCardInfo(cardID: id, noteID: note, interval: card["interval"] as? Int ?? 0,
                                queue: card["queue"] as? Int ?? 0)
        }
    }

    func addNote(deck: String, modelName: String, fields: [String: String], tags: [String]) async throws -> Int {
        let result = try await invoke("addNote", ["note": [
            "deckName": deck,
            "modelName": modelName,
            "fields": fields,
            "tags": tags,
            // Duplicates are the planner's business: it adopts or leaves notes for the same term.
            "options": ["allowDuplicate": true],
        ] as [String: Any]])
        guard let id = result as? Int else { throw AnkiSyncError.anki("Anki didn't add the note.") }
        return id
    }

    func updateNoteFields(_ noteID: Int, fields: [String: String]) async throws {
        _ = try await invoke("updateNoteFields", ["note": ["id": noteID, "fields": fields] as [String: Any]])
    }

    func suspend(cards: [Int]) async throws {
        guard !cards.isEmpty else { return }
        _ = try await invoke("suspend", ["cards": cards])
    }

    func unsuspend(cards: [Int]) async throws {
        guard !cards.isEmpty else { return }
        _ = try await invoke("unsuspend", ["cards": cards])
    }

    func addTags(notes: [Int], tags: [String]) async throws {
        guard !notes.isEmpty else { return }
        _ = try await invoke("addTags", ["notes": notes, "tags": tags.joined(separator: " ")])
    }

    func removeTags(notes: [Int], tags: [String]) async throws {
        guard !notes.isEmpty else { return }
        _ = try await invoke("removeTags", ["notes": notes, "tags": tags.joined(separator: " ")])
    }

    // MARK: - Transport

    /// Sends one action and returns its `result`, or throws its `error`.
    private func invoke(_ action: String, _ params: [String: Any] = [:]) async throws -> Any? {
        var body: [String: Any] = ["action": action, "version": Self.apiVersion]
        if !params.isEmpty { body["params"] = params }
        if let apiKey { body["key"] = apiKey }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        do {
            (data, _) = try await session.data(for: request)
        } catch let error as URLError where Self.isUnreachable(error) {
            throw AnkiSyncError.notRunning
        } catch {
            throw AnkiSyncError.other(error.localizedDescription)
        }
        return try Self.result(from: data)
    }

    /// AnkiConnect answers `{"result": …, "error": null}`.
    static func result(from data: Data) throws -> Any? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let response = object as? [String: Any]
        else { throw AnkiSyncError.other("AnkiConnect sent an unexpected reply.") }
        if let error = response["error"] as? String {
            if error.localizedCaseInsensitiveContains("valid api key") { throw AnkiSyncError.unauthorized }
            throw AnkiSyncError.anki(error)
        }
        let result = response["result"]
        return result is NSNull ? nil : result
    }

    private static func isUnreachable(_ error: URLError) -> Bool {
        [.cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .timedOut, .notConnectedToInternet,
         .badURL, .unsupportedURL].contains(error.code)
    }
}
