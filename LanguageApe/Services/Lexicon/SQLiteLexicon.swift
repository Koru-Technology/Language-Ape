import Foundation
import os
import SQLite3

/// `Lexicon` backed by the bundled, read-only `lexicon.sqlite` (schema: tools/lexicon/schema.sql).
///
/// The file is opened in place from the app bundle as an immutable, read-only, memory-mapped
/// database. One connection with prepared statements is shared behind a lock, so the type is safe
/// to use from any thread. Lookups are cached; small tables (rules, sources) are loaded once.
nonisolated final class SQLiteLexicon: Lexicon, @unchecked Sendable {
    /// The database inside the app bundle, or nil if it isn't there (or can't be opened).
    static func bundled(in bundle: Bundle = .main) -> SQLiteLexicon? {
        let url = bundle.url(forResource: "lexicon", withExtension: "sqlite")
            ?? bundle.url(forResource: "lexicon", withExtension: "sqlite", subdirectory: "Lexicon")
        return url.flatMap(SQLiteLexicon.init(url:))
    }

    private let lock = NSLock()
    /// The database URI, kept so a broken connection can be reopened.
    private let uri: String
    private var db: OpaquePointer?
    private var formStatement: OpaquePointer?
    private var lemmaStatement: OpaquePointer?
    private var particleStatement: OpaquePointer?
    private var inseparableStatement: OpaquePointer?
    /// Nil for databases older than schema v2, which have no idiom tables.
    private var idiomStatement: OpaquePointer?

    // Caches, guarded by `lock`.
    private var analysisCache: [String: [Analysis]] = [:]
    private var lemmaCache: [String: [LexiconEntry]] = [:]
    private var particleCache: [String: [String]] = [:]
    private var idiomCache: [String: [Idiom]] = [:]
    private var cachedSuffixRules: [(suffix: String, replacement: String, pos: PartOfSpeech, count: Int)]?
    private var cachedArticleRules: [ArticleRule]?
    private var cachedSources: [LexiconSource]?
    private var cachedMetadata: [String: String]?
    private static let cacheLimit = 20_000

    /// Columns read for every `LexiconEntry`, in `entry(from:at:)` order.
    private static let lemmaColumns = """
        l.id, l.lemma, l.pos, l.articles, l.plural, l.diminutive, l.separable_particle, l.base_verb,
        l.auxiliary, l.past_singular, l.past_plural, l.past_participle, l.verb_class, l.gloss,
        l.frequency, l.wiktionary_title
        """

    /// Opens the database at `url` read-only. Nil when the file is missing or isn't a lexicon.
    init?(url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        // `immutable=1`: the file never changes, so SQLite skips locking and journal files.
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = "file"
        components?.queryItems = [URLQueryItem(name: "immutable", value: "1")]
        uri = components?.string ?? url.absoluteString
        guard openConnection() else { return nil }
    }

    /// Opens the database and prepares the statements. False if the file isn't a lexicon.
    private func openConnection() -> Bool {
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(uri, &db, flags, nil) == SQLITE_OK else {
            sqlite3_close(db)
            db = nil
            return false
        }
        sqlite3_exec(db, "PRAGMA query_only = 1; PRAGMA mmap_size = 268435456;", nil, nil, nil)
        guard
            let form = prepare("""
                SELECT f.feats, \(Self.lemmaColumns) FROM form f JOIN lemma l ON l.id = f.lemma_id
                WHERE f.form = ?1
                """),
            let lemma = prepare("SELECT '', \(Self.lemmaColumns) FROM lemma l WHERE l.lemma IN (?1, ?2, ?3)"),
            let particle = prepare("""
                SELECT DISTINCT separable_particle FROM lemma
                WHERE base_verb = ?1 AND separable_particle IS NOT NULL ORDER BY frequency DESC
                """),
            let inseparable = prepare("SELECT 1 FROM inseparable_verb WHERE lemma = ?1")
        else {
            sqlite3_close(db)
            db = nil
            return false
        }
        formStatement = form
        lemmaStatement = lemma
        particleStatement = particle
        inseparableStatement = inseparable
        idiomStatement = prepare("""
            SELECT i.id, i.phrase, i.verb_lemma, i.words, i.gloss, i.frequency, i.wiktionary_title
            FROM idiom_key k JOIN idiom i ON i.id = k.idiom_id
            WHERE k.lemma = ?1 ORDER BY i.frequency DESC, i.phrase
            """)
        return true
    }

    /// Closes the connection and its statements.
    private func closeConnection() {
        for statement in [formStatement, lemmaStatement, particleStatement, inseparableStatement, idiomStatement] {
            sqlite3_finalize(statement)
        }
        formStatement = nil
        lemmaStatement = nil
        particleStatement = nil
        inseparableStatement = nil
        idiomStatement = nil
        sqlite3_close(db)
        db = nil
    }

    deinit {
        closeConnection()
    }

    // MARK: - Lexicon

    func analyses(of form: String) -> [Analysis] {
        let key = Self.normalize(form)
        guard !key.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }
        if let cached = analysisCache[key] { return cached }

        var (result, ok) = withRetry { () -> ([Analysis], Bool) in
            var result: [Analysis] = []
            var seen = Set<String>()
            func add(_ analysis: Analysis) {
                if seen.insert("\(analysis.entry.id)|\(analysis.features)").inserted { result.append(analysis) }
            }
            var ok = query(formStatement, bind: [key]) { add(Self.analysis(from: $0)) }
            // The lemma itself should be in `form` with features "", but don't depend on it.
            if !result.contains(where: { $0.features.isEmpty }) {
                ok = query(lemmaStatement, bind: [key, form, form.capitalized]) { add(Self.analysis(from: $0)) } && ok
            }
            return (result, ok)
        }
        // Most frequent entry first; for one entry, the lemma reading before inflected readings.
        result = result.enumerated().sorted { a, b in
            if a.element.entry.frequency != b.element.entry.frequency {
                return a.element.entry.frequency > b.element.entry.frequency
            }
            if a.element.entry.id == b.element.entry.id, a.element.features.isEmpty != b.element.features.isEmpty {
                return a.element.features.isEmpty
            }
            return a.offset < b.offset
        }.map(\.element)

        guard ok else { return result }   // never cache a failed lookup
        if analysisCache.count >= Self.cacheLimit { analysisCache.removeAll(keepingCapacity: true) }
        analysisCache[key] = result
        return result
    }

    func entries(lemma: String) -> [LexiconEntry] {
        let trimmed = lemma.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let key = Self.normalize(trimmed)
        lock.lock()
        defer { lock.unlock() }
        if let cached = lemmaCache[key] { return cached }
        var (result, ok) = withRetry { () -> ([LexiconEntry], Bool) in
            var result: [LexiconEntry] = []
            let ok = query(lemmaStatement, bind: [key, trimmed, key.capitalized]) { row in
                let entry = Self.entry(from: row, at: 1)
                if !result.contains(where: { $0.id == entry.id }) { result.append(entry) }
            }
            return (result, ok)
        }
        result.sort { $0.frequency > $1.frequency }
        guard ok else { return result }
        if lemmaCache.count >= Self.cacheLimit { lemmaCache.removeAll(keepingCapacity: true) }
        lemmaCache[key] = result
        return result
    }

    func separableParticles(forBaseVerb baseVerb: String) -> [String] {
        let key = Self.normalize(baseVerb)
        lock.lock()
        defer { lock.unlock() }
        if let cached = particleCache[key] { return cached }
        let (result, ok) = withRetry { () -> ([String], Bool) in
            var result: [String] = []
            let ok = query(particleStatement, bind: [key]) { row in
                if let particle = Self.text(row, 0), !result.contains(particle) { result.append(particle) }
            }
            return (result, ok)
        }
        guard ok else { return result }
        particleCache[key] = result
        return result
    }

    func isInseparable(_ lemma: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let key = lemma.lowercased().precomposedStringWithCanonicalMapping
        return withRetry { () -> (Bool, Bool) in
            var found = false
            let ok = query(inseparableStatement, bind: [key]) { _ in found = true }
            return (found, ok)
        }.0
    }

    func suffixRules(for form: String) -> [(suffix: String, replacement: String, pos: PartOfSpeech)] {
        let form = Self.normalize(form)
        lock.lock()
        defer { lock.unlock() }
        if cachedSuffixRules == nil {
            var rules: [(suffix: String, replacement: String, pos: PartOfSpeech, count: Int)] = []
            queryAll("SELECT suffix, replacement, pos, count FROM suffix_rule") { row in
                rules.append((Self.text(row, 0) ?? "", Self.text(row, 1) ?? "",
                              PartOfSpeech(rawValue: Self.text(row, 2) ?? "") ?? .other,
                              Int(sqlite3_column_int64(row, 3))))
            }
            // Longest (most specific) suffix first, then the best-supported rewrite.
            cachedSuffixRules = rules.sorted {
                $0.suffix.count != $1.suffix.count ? $0.suffix.count > $1.suffix.count : $0.count > $1.count
            }
        }
        return (cachedSuffixRules ?? [])
            .filter { form.hasSuffix($0.suffix) && form.count > $0.suffix.count }
            .map { ($0.suffix, $0.replacement, $0.pos) }
    }

    var articleRules: [ArticleRule] {
        lock.lock()
        defer { lock.unlock() }
        if let cachedArticleRules { return cachedArticleRules }
        var rules: [ArticleRule] = []
        queryAll("SELECT id, pattern, article, precision, support, description FROM article_rule ORDER BY precision DESC") { row in
            guard let article = Article(rawValue: Self.text(row, 2) ?? "") else { return }
            rules.append(ArticleRule(id: Self.text(row, 0) ?? "", pattern: Self.text(row, 1) ?? "",
                                     article: article, precision: sqlite3_column_double(row, 3),
                                     support: Int(sqlite3_column_int64(row, 4)),
                                     description: Self.text(row, 5) ?? ""))
        }
        cachedArticleRules = rules
        return rules
    }

    var sources: [LexiconSource] {
        lock.lock()
        defer { lock.unlock() }
        if let cachedSources { return cachedSources }
        var result: [LexiconSource] = []
        queryAll("""
            SELECT id, name, url, version, license, license_url, attribution, modification_note
            FROM source ORDER BY id
            """) { row in
            result.append(LexiconSource(
                id: Int(sqlite3_column_int64(row, 0)), name: Self.text(row, 1) ?? "",
                url: Self.text(row, 2).flatMap(URL.init(string:)), version: Self.text(row, 3) ?? "",
                license: Self.text(row, 4) ?? "", licenseURL: Self.text(row, 5).flatMap(URL.init(string:)),
                attribution: Self.text(row, 6) ?? "", modificationNote: Self.text(row, 7) ?? ""))
        }
        cachedSources = result
        return result
    }

    /// Idioms indexed under the content-word lemma `lemma`, most frequent first.
    /// Empty for databases without the idiom tables (schema v1).
    func idioms(containing lemma: String) -> [Idiom] {
        let key = Self.normalize(lemma)
        guard !key.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }
        if let cached = idiomCache[key] { return cached }
        // A database without idiom tables has no statement: that's "no idioms", not a failure.
        guard idiomStatement != nil else { return [] }
        let (result, ok) = withRetry { () -> ([Idiom], Bool) in
            var result: [Idiom] = []
            let ok = query(idiomStatement, bind: [key]) { row in
                result.append(Idiom(
                    id: Int(sqlite3_column_int64(row, 0)),
                    phrase: Self.text(row, 1) ?? "",
                    verbLemma: Self.text(row, 2),
                    words: (Self.text(row, 3) ?? "").split(separator: " ").map(String.init),
                    gloss: Self.text(row, 4) ?? "",
                    frequency: sqlite3_column_double(row, 5),
                    wiktionaryTitle: Self.text(row, 6) ?? ""))
            }
            return (result, ok)
        }
        if idiomCache.count >= Self.cacheLimit { idiomCache.removeAll(keepingCapacity: true) }
        guard ok else { return result }
        idiomCache[key] = result
        return result
    }

    /// The `meta` table: schema_version, built_at, counts, ...
    var metadata: [String: String] {
        lock.lock()
        defer { lock.unlock() }
        if let cachedMetadata { return cachedMetadata }
        var result: [String: String] = [:]
        queryAll("SELECT key, value FROM meta") { row in
            if let key = Self.text(row, 0) { result[key] = Self.text(row, 1) ?? "" }
        }
        cachedMetadata = result
        return result
    }

    // MARK: - SQLite helpers (call with `lock` held, except during init)

    private func prepare(_ sql: String) -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v3(db, sql, -1, UInt32(SQLITE_PREPARE_PERSISTENT), &statement, nil) == SQLITE_OK else {
            sqlite3_finalize(statement)
            return nil
        }
        return statement
    }

    /// Runs a prepared statement. Returns false (and logs) if SQLite reports an error, so callers
    /// never mistake a failed query for "no results" and cache it.
    @discardableResult
    private func query(_ statement: OpaquePointer?, bind values: [String], row: (OpaquePointer) -> Void) -> Bool {
        guard let statement else { return false }
        defer {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
        }
        for (index, value) in values.enumerated() {
            sqlite3_bind_text(statement, Int32(index + 1), value, -1, Self.transient)
        }
        var code = sqlite3_step(statement)
        while code == SQLITE_ROW {
            row(statement)
            code = sqlite3_step(statement)
        }
        guard code == SQLITE_DONE else {
            Self.log.error("Lexicon query failed (\(code, privacy: .public)): \(String(cString: sqlite3_errmsg(self.db)), privacy: .public)")
            return false
        }
        return true
    }

    /// Runs `body` (one or more queries). If any fails, reopens the connection and runs it once more.
    /// SQLite reports `SQLITE_IOERR_VNODE` when the file under an open connection is replaced (the
    /// Simulator does this to installed apps; an app update could too); a fresh connection recovers.
    private func withRetry<T>(_ body: () -> (T, Bool)) -> (T, Bool) {
        let first = body()
        guard !first.1 else { return first }
        closeConnection()
        guard openConnection() else { return first }
        return body()
    }

    private static let log = Logger(subsystem: "technology.koru.language-ape", category: "lexicon")

    /// One-off query for small tables. A missing table (older database) yields no rows.
    private func queryAll(_ sql: String, row: (OpaquePointer) -> Void) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            sqlite3_finalize(statement)
            return
        }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW { row(statement) }
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static func text(_ row: OpaquePointer, _ column: Int32) -> String? {
        guard let pointer = sqlite3_column_text(row, column) else { return nil }
        return String(cString: pointer)
    }

    /// Comma-separated column → trimmed, non-empty values.
    private static func list(_ row: OpaquePointer, _ column: Int32) -> [String] {
        (text(row, column) ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func analysis(from row: OpaquePointer) -> Analysis {
        Analysis(entry: entry(from: row, at: 1), features: text(row, 0) ?? "")
    }

    /// Decodes `lemmaColumns` starting at column `first`.
    private static func entry(from row: OpaquePointer, at first: Int32) -> LexiconEntry {
        func string(_ offset: Int32) -> String? {
            text(row, first + offset).flatMap { $0.isEmpty ? nil : $0 }
        }
        let lemma = string(1) ?? ""
        return LexiconEntry(
            id: Int(sqlite3_column_int64(row, first)),
            lemma: lemma,
            pos: PartOfSpeech(rawValue: string(2) ?? "") ?? .other,
            articles: list(row, first + 3).compactMap(Article.init(rawValue:)),
            plural: string(4),
            diminutive: string(5),
            separableParticle: string(6),
            baseVerb: string(7),
            auxiliaries: list(row, first + 8),
            pastSingular: string(9),
            pastPlural: string(10),
            pastParticiple: string(11),
            verbClass: string(12),
            gloss: string(13),
            frequency: sqlite3_column_double(row, first + 14),
            wiktionaryTitle: string(15) ?? lemma)
    }

    static func normalize(_ form: String) -> String {
        form.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping
    }
}
