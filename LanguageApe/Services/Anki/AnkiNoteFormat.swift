import Foundation

/// How a Study List word looks in Anki: the "Language Ape (Dutch)" note type, its fields, and the
/// conversion between the app's plain text and Anki's HTML field values.
///
/// Sync compares plain text (`Fields`), so Anki's editor markup (`<div>`, `&nbsp;`) never looks
/// like an edit. HTML is produced only when writing to Anki.
enum AnkiNoteFormat {
    static let noteTypeName = "Language Ape (Dutch)"
    /// On every note the app adds.
    static let tag = "language-ape"
    /// On notes whose word was deleted from the Study List: suspended rather than deleted, so their
    /// review history stays.
    static let removedTag = "language-ape-removed"
    /// Finds every note of the app's note type, in any deck.
    static var searchQuery: String { "\"note:\(noteTypeName)\"" }

    /// The note type's fields, in order. Term comes first so Anki sorts and checks duplicates by it.
    /// Never rename or reorder: `AnkiSync` only adds missing fields to an existing note type.
    enum Field: String, CaseIterable, Sendable {
        case term = "Term"
        case translation = "Translation"
        case dictionaryForm = "DictionaryForm"
        case context = "Context"
        case note = "Note"
        case story = "Story"
        /// Non-empty ("y") when the learner wants a production card too.
        case reverse = "Reverse"
        /// `SavedWord.id`: how notes and words find each other.
        case id = "LanguageApeID"

        /// Edited on both sides and merged. The rest are the app's and only flow to Anki.
        var isTwoWay: Bool { self == .translation || self == .note }
    }

    /// Plain-text field values by field.
    typealias Fields = [Field: String]

    // MARK: - Words ↔ fields

    /// A word's fields as the app sees them: plain text, trimmed.
    static func fields(term: String, translation: String, dictionaryForm: String?, context: String,
                       note: String, storyTitle: String?, wantsReverse: Bool, id: UUID) -> Fields {
        [.term: term, .translation: translation, .dictionaryForm: dictionaryForm ?? "", .context: context,
         .note: note, .story: storyTitle ?? "", .reverse: wantsReverse ? "y" : "", .id: id.uuidString]
            .mapValues(normalized)
    }

    /// Plain text from Anki's field values (by field name); fields the note lacks are empty.
    static func fields(fromHTML values: [String: String]) -> Fields {
        var fields = Fields()
        for field in Field.allCases { fields[field] = plainText(fromHTML: values[field.rawValue] ?? "") }
        return fields
    }

    /// Anki field values for `fields`. Context gets the saved term in bold when `savedTerm` is given.
    static func html(for fields: Fields, savedTerm: SavedTerm? = nil) -> [String: String] {
        var values: [String: String] = [:]
        for (field, text) in fields {
            if field == .context, let savedTerm, normalized(savedTerm.context) == text, !text.isEmpty {
                values[field.rawValue] = contextHTML(of: savedTerm)
            } else {
                values[field.rawValue] = html(fromPlainText: text)
            }
        }
        return values
    }

    // MARK: - Snapshot

    /// The JSON kept in `SavedWord.ankiSnapshot`.
    static func encodeSnapshot(_ fields: Fields) -> String {
        let object = Dictionary(uniqueKeysWithValues: fields.map { ($0.key.rawValue, $0.value) })
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Nil for an empty or unreadable snapshot: the word has never been synced.
    static func decodeSnapshot(_ json: String) -> Fields? {
        guard !json.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: String]
        else { return nil }
        var fields = Fields()
        for (name, value) in object {
            if let field = Field(rawValue: name) { fields[field] = value }
        }
        return fields
    }

    // MARK: - HTML

    /// Trimmed, with Windows line endings unified, so equal text compares equal.
    static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func html(fromPlainText text: String) -> String {
        escape(text).replacingOccurrences(of: "\n", with: "<br>")
    }

    /// The context sentence with the saved term in `<b>`, matched as the reader matches it.
    static func contextHTML(of saved: SavedTerm) -> String {
        let (text, ranges) = SavedWordDisplay.highlightedRanges(of: saved)
        var result = ""
        var position = text.startIndex
        for range in ranges {
            result += html(fromPlainText: String(text[position..<range.lowerBound]))
            result += "<b>" + html(fromPlainText: String(text[range])) + "</b>"
            position = range.upperBound
        }
        result += html(fromPlainText: String(text[position...]))
        return result
    }

    /// Anki's HTML as plain text: line breaks and blocks become newlines, other tags go, entities
    /// are decoded, and the result is `normalized`.
    static func plainText(fromHTML html: String) -> String {
        var text = html.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "")
        text = text.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"</(div|p|li)>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
        text = decodeEntities(text)
        text = text.replacingOccurrences(of: "\u{00A0}", with: " ")
        return normalized(text)
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let namedEntities = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}"]

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var rest = Substring(text)
        while let ampersand = rest.firstIndex(of: "&") {
            result += rest[..<ampersand]
            let afterAmpersand = rest.index(after: ampersand)
            guard let semicolon = rest[afterAmpersand...].prefix(10).firstIndex(of: ";") else {
                result += "&"
                rest = rest[afterAmpersand...]
                continue
            }
            let name = rest[afterAmpersand..<semicolon]
            if let decoded = decodeEntity(name) {
                result += decoded
                rest = rest[rest.index(after: semicolon)...]
            } else {
                result += "&"
                rest = rest[afterAmpersand...]
            }
        }
        return result + rest
    }

    private static func decodeEntity(_ name: Substring) -> String? {
        if let named = namedEntities[name.lowercased()] { return named }
        guard name.hasPrefix("#") else { return nil }
        let digits = name.dropFirst()
        let value = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }

    // MARK: - Note type

    static let css = """
        .card { font-family: -apple-system, "Helvetica Neue", sans-serif; font-size: 22px; text-align: center; \
        color: #1c1a17; background: #fbf8f0; }
        .nightMode.card, .night_mode .card { color: #eee; background: #1e1e1e; }
        .term { font-size: 1.6em; font-weight: 600; }
        .context { font-size: 0.8em; color: #666; margin-top: 1em; }
        .context b { color: inherit; background: rgba(255, 214, 0, 0.35); }
        .nightMode .context, .night_mode .context { color: #aaa; }
        .translation { font-size: 1.3em; }
        .form, .note { font-size: 0.75em; color: #777; margin-top: 0.6em; }
        """

    struct CardTemplate: Hashable, Sendable {
        let name: String
        let front: String
        let back: String
    }

    private static let recognitionFront = """
        <div class="term">{{Term}}</div>{{tts nl_NL:Term}}
        {{#Context}}<div class="context">{{Context}}</div>{{/Context}}
        """

    /// Anki only makes this card when Reverse is non-empty (the front would otherwise be empty).
    private static let production = CardTemplate(
        name: "Production",
        front: """
            {{#Reverse}}<div class="translation">{{Translation}}</div>{{/Reverse}}
            """,
        back: """
            {{FrontSide}}
            <hr id="answer">
            <div class="term">{{Term}}</div>{{tts nl_NL:Term}}
            {{#Context}}<div class="context">{{Context}}</div>{{/Context}}
            {{#Note}}<div class="note">{{Note}}</div>{{/Note}}
            """)

    /// The card templates. When changing them, add the old set to `earlierCardTemplates`, so
    /// note types still using it are upgraded.
    static let cardTemplates = [
        CardTemplate(
            name: "Recognition",
            front: recognitionFront,
            back: """
                {{FrontSide}}
                <hr id="answer">
                <div class="translation">{{Translation}}</div>
                {{#DictionaryForm}}<div class="form">Dictionary form: {{DictionaryForm}}</div>{{/DictionaryForm}}
                {{#Note}}<div class="note">{{Note}}</div>{{/Note}}
                """),
        production,
    ]

    /// Template sets earlier versions created, exactly as they wrote them.
    static let earlierCardTemplates: [[CardTemplate]] = [
        // v1: showed the story the word came from on the Recognition back.
        [CardTemplate(
            name: "Recognition",
            front: recognitionFront,
            back: """
                {{FrontSide}}
                <hr id="answer">
                <div class="translation">{{Translation}}</div>
                {{#DictionaryForm}}<div class="form">Dictionary form: {{DictionaryForm}}</div>{{/DictionaryForm}}
                {{#Note}}<div class="note">{{Note}}</div>{{/Note}}
                {{#Story}}<div class="story">From “{{Story}}”</div>{{/Story}}
                """),
         production],
    ]

    /// Whether a note type's templates should be replaced with `cardTemplates`: only when they are
    /// exactly a set an earlier version made. Templates the learner has edited are theirs.
    static func shouldUpgradeTemplates(_ existing: [CardTemplate]) -> Bool {
        let existing = Set(existing)
        return existing != Set(cardTemplates) && earlierCardTemplates.contains { Set($0) == existing }
    }
}
