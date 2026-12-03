import Foundation
import SQLite3
import Testing
@testable import LanguageApe

/// `SQLiteLexicon` against a tiny database built from tools/lexicon/schema.sql.
struct SQLiteLexiconTests {
    /// Creates a fixture database in a temporary folder and opens it.
    private func makeLexicon(extraSQL: String = "") throws -> (SQLiteLexicon, URL) {
        let schemaURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "tools/lexicon/schema.sql")
        guard let schema = try? String(contentsOf: schemaURL, encoding: .utf8) else {
            // On a physical device the repository isn't reachable.
            try Test.cancel("tools/lexicon/schema.sql isn't readable from this test host.")
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "lexicon-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "lexicon.sqlite")

        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        for sql in [schema, Self.fixtureRows, extraSQL] where !sql.isEmpty {
            var error: UnsafeMutablePointer<CChar>?
            let status = sqlite3_exec(db, sql, nil, nil, &error)
            #expect(status == SQLITE_OK, "\(error.map { String(cString: $0) } ?? "")")
            sqlite3_free(error)
        }
        let lexicon = try #require(SQLiteLexicon(url: url))
        return (lexicon, url)
    }

    private static let fixtureRows = """
        INSERT INTO meta VALUES ('schema_version', '1'), ('lemma_count', '6');
        INSERT INTO source VALUES (1, 'Wiktionary', 'https://en.wiktionary.org', '2026-10-30', 'CC BY-SA 4.0',
            'https://creativecommons.org/licenses/by-sa/4.0/', '© Wiktionary contributors', 'Converted to SQLite');
        INSERT INTO lemma (id, lemma, pos, articles, plural, diminutive, gloss, frequency, wiktionary_title) VALUES
            (1, 'huis', 'noun', 'het', 'huizen', 'huisje', 'house; home', 5.9, 'huis'),
            (2, 'schilderij', 'noun', 'het,de', 'schilderijen', NULL, 'painting', 4.2, 'schilderij'),
            (5, 'Huizen', 'name', NULL, NULL, NULL, 'a town', 4.4, 'Huizen'),
            (6, 'café', 'noun', 'het', 'cafés', NULL, 'café', 4.6, 'café');
        INSERT INTO lemma (id, lemma, pos, separable_particle, base_verb, auxiliary, past_singular, past_plural,
            past_participle, verb_class, gloss, frequency, wiktionary_title) VALUES
            (3, 'huizen', 'verb', NULL, NULL, 'hebben', 'huisde', 'huisden', 'gehuisd', 'weak', 'to dwell', 3.1, 'huizen'),
            (4, 'opbellen', 'verb', 'op', 'bellen', 'hebben', 'belde', 'belden', 'opgebeld', 'weak', 'to phone', 3.8, 'opbellen'),
            (7, 'aanbellen', 'verb', 'aan', 'bellen', 'hebben', 'belde', 'belden', 'aangebeld', 'weak', 'to ring the bell', 2.9, 'aanbellen'),
            (8, 'vergaan', 'verb', NULL, NULL, 'zijn,hebben', 'verging', 'vergingen', 'vergaan', 'irregular', 'to perish', 3.0, 'vergaan');
        INSERT INTO form VALUES ('huis', 1, ''), ('huizen', 1, 'plural'), ('huisje', 1, 'diminutive'),
            ('huizen', 3, 'infinitive'), ('huizen', 5, ''), ('opbellen', 4, 'infinitive'), ('opgebeld', 4, 'past participle'),
            ('schilderij', 2, ''), ('café', 6, '');
        INSERT INTO inseparable_verb VALUES ('voorkómen'), ('ondernemen');
        INSERT INTO article_rule VALUES ('diminutive', '*je', 'het', 1.0, 1200, 'Diminutives (-je) are always het.'),
            ('suffix-heid', '*heid', 'de', 0.999, 900, 'Words ending in -heid are de.');
        INSERT INTO suffix_rule VALUES ('en', '', 'noun', 500), ('den', 'en', 'verb', 40), ('heden', 'heid', 'noun', 80),
            ('en', 'e', 'noun', 30);
        """

    @Test func decodesAnEntry() throws {
        let (lexicon, _) = try makeLexicon()
        let huis = try #require(lexicon.entries(lemma: "huis").first)
        #expect(huis.id == 1)
        #expect(huis.pos == .noun)
        #expect(huis.articles == [.het])
        #expect(huis.plural == "huizen")
        #expect(huis.diminutive == "huisje")
        #expect(huis.gloss == "house; home")
        #expect(huis.frequency == 5.9)
        #expect(huis.wiktionaryURL?.absoluteString == "https://en.wiktionary.org/wiki/huis#Dutch")
        #expect(huis.separableParticle == nil)

        let schilderij = try #require(lexicon.entries(lemma: "schilderij").first)
        #expect(schilderij.articles == [.het, .de])

        let opbellen = try #require(lexicon.entries(lemma: "opbellen").first)
        #expect(opbellen.isSeparable)
        #expect(opbellen.separableParticle == "op")
        #expect(opbellen.baseVerb == "bellen")
        #expect(opbellen.auxiliaries == ["hebben"])
        #expect(opbellen.pastSingular == "belde")   // the verb part; the particle is separate
        #expect(opbellen.pastParticiple == "opgebeld")
        #expect(opbellen.verbClass == "weak")
        #expect(lexicon.entries(lemma: "vergaan").first?.auxiliaries == ["zijn", "hebben"])
    }

    @Test func analysesAreRankedByFrequency() throws {
        let (lexicon, _) = try makeLexicon()
        let analyses = lexicon.analyses(of: "huizen")
        #expect(analyses.map(\.entry.id) == [1, 5, 3])
        #expect(analyses.map(\.features) == ["plural", "", "infinitive"])
        #expect(lexicon.analyses(of: "opgebeld").first?.entry.lemma == "opbellen")
        #expect(lexicon.analyses(of: "opgebeld").first?.features == "past participle")
    }

    @Test func lookupIgnoresCaseWhitespaceAndUnicodeForm() throws {
        let (lexicon, _) = try makeLexicon()
        #expect(lexicon.analyses(of: "Huis").first?.entry.id == 1)
        #expect(lexicon.analyses(of: " HUISJE ").first?.features == "diminutive")
        // "café" with a combining accent (NFD) finds the precomposed form.
        #expect(lexicon.analyses(of: "cafe\u{301}").first?.entry.id == 6)
        #expect(lexicon.entries(lemma: "HUIS").first?.id == 1)
        #expect(lexicon.analyses(of: "").isEmpty)
        #expect(lexicon.analyses(of: "fiets").isEmpty)
        #expect(!lexicon.contains("fiets"))
        #expect(lexicon.contains("huisje"))
    }

    @Test func lemmaRowsAreFoundEvenWithoutAFormRow() throws {
        // vergaan has no rows in `form`; looking up its dictionary form still finds it.
        let (lexicon, _) = try makeLexicon()
        let analyses = lexicon.analyses(of: "vergaan")
        #expect(analyses.map(\.entry.id) == [8])
        #expect(analyses.first?.features == "")
    }

    @Test func separableParticlesForABaseVerb() throws {
        let (lexicon, _) = try makeLexicon()
        #expect(lexicon.separableParticles(forBaseVerb: "bellen") == ["op", "aan"])
        #expect(lexicon.separableParticles(forBaseVerb: "lopen").isEmpty)
        #expect(lexicon.isInseparable("voorkómen"))
        #expect(lexicon.isInseparable("Ondernemen"))
        #expect(!lexicon.isInseparable("opbellen"))
    }

    @Test func suffixRulesMostSpecificFirst() throws {
        let (lexicon, _) = try makeLexicon()
        let rules = lexicon.suffixRules(for: "mogelijkheden")
        #expect(rules.map(\.suffix) == ["heden", "den", "en", "en"])
        #expect(rules.first?.replacement == "heid")
        #expect(rules.first?.pos == .noun)
        // Among equal suffixes, the better supported rule first.
        #expect(rules.suffix(2).map(\.replacement) == ["", "e"])
        #expect(lexicon.suffixRules(for: "en").isEmpty)   // a rule never consumes the whole word
    }

    @Test func articleRulesSourcesAndMetadata() throws {
        let (lexicon, _) = try makeLexicon()
        #expect(lexicon.articleRules.map(\.id) == ["diminutive", "suffix-heid"])
        let diminutive = try #require(lexicon.articleRules.first)
        #expect(diminutive.article == .het)
        #expect(diminutive.support == 1200)
        #expect(diminutive.matches("huisje"))
        #expect(!diminutive.matches("huis"))
        let source = try #require(lexicon.sources.first)
        #expect(source.license == "CC BY-SA 4.0")
        #expect(source.licenseURL?.host() == "creativecommons.org")
        #expect(source.attribution == "© Wiktionary contributors")
        #expect(lexicon.metadata["schema_version"] == "1")
    }

    @Test func missingOrInvalidFilesDontOpen() throws {
        let missing = FileManager.default.temporaryDirectory.appending(path: "no-such-\(UUID().uuidString).sqlite")
        #expect(SQLiteLexicon(url: missing) == nil)
        let garbage = FileManager.default.temporaryDirectory.appending(path: "garbage-\(UUID().uuidString).sqlite")
        try Data("not a database".utf8).write(to: garbage)
        #expect(SQLiteLexicon(url: garbage) == nil)
    }

    @Test func pathsWithSpacesOpen() throws {
        let (_, url) = try makeLexicon()
        let spaced = url.deletingLastPathComponent().appending(path: "with space").appending(path: "lexicon.sqlite")
        try FileManager.default.createDirectory(at: spaced.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: url, to: spaced)
        #expect(SQLiteLexicon(url: spaced)?.analyses(of: "huis").first?.entry.id == 1)
    }

    @Test func concurrentLookupsAreSafe() async throws {
        let (lexicon, _) = try makeLexicon()
        let words = ["huis", "huizen", "huisje", "opgebeld", "schilderij", "fiets", "café"]
        let counts = await withTaskGroup(of: Int.self) { group in
            for index in 0..<400 {
                group.addTask { lexicon.analyses(of: words[index % words.count]).count }
            }
            var counts: [Int] = []
            for await count in group { counts.append(count) }
            return counts
        }
        #expect(counts.count == 400)
        #expect(counts.reduce(0, +) > 0)
    }

    // MARK: - Idioms (schema v2)

    private static let idiomRows = """
        INSERT INTO idiom VALUES
            (1, 'te maken hebben', 'hebben', 'te maken hebben', 'to have to do (with)', 5.99, 'te maken hebben'),
            (2, 'te wensen overlaten', 'overlaten', 'te wensen overlaten', 'to leave a lot to be desired', 3.64,
             'te wensen overlaten'),
            (3, 'munt slaan uit', 'slaan', 'munt slaan uit', 'to cash in on', 3.98, ''),
            (4, 'nodig hebben', 'hebben', 'nodig hebben', 'to need', 6.04, 'nodig hebben');
        INSERT INTO idiom_key VALUES ('maken', 1), ('hebben', 1), ('wensen', 2), ('wens', 2), ('overlaten', 2),
            ('munt', 3), ('slaan', 3), ('nodig', 4), ('hebben', 4);
        """

    @Test func idiomsAreFoundByContentWordLemma() throws {
        let (lexicon, _) = try makeLexicon(extraSQL: Self.idiomRows)
        let idiom = try #require(lexicon.idioms(containing: "wens").first)
        #expect(idiom.id == 2)
        #expect(idiom.phrase == "te wensen overlaten")
        #expect(idiom.verbLemma == "overlaten")
        #expect(idiom.words == ["te", "wensen", "overlaten"])
        #expect(idiom.gloss == "to leave a lot to be desired")
        #expect(idiom.frequency == 3.64)
        #expect(idiom.wiktionaryURL?.absoluteString == "https://en.wiktionary.org/wiki/te%20wensen%20overlaten#Dutch")
        #expect(lexicon.idioms(containing: "  WENSEN ").map(\.id) == [2])
    }

    @Test func idiomsAreRankedByFrequency() throws {
        let (lexicon, _) = try makeLexicon(extraSQL: Self.idiomRows)
        #expect(lexicon.idioms(containing: "hebben").map(\.phrase) == ["nodig hebben", "te maken hebben"])
    }

    @Test func idiomsWithoutAVerbOrWiktionaryPage() throws {
        let (lexicon, _) = try makeLexicon(extraSQL: Self.idiomRows + """
            INSERT INTO idiom VALUES (5, 'tot nu toe', NULL, 'tot nu toe', 'so far', 6.48, 'tot nu toe');
            INSERT INTO idiom_key VALUES ('nu', 5);
            """)
        #expect(try #require(lexicon.idioms(containing: "nu").first).verbLemma == nil)
        // Curated idioms have no Wiktionary page: an empty title.
        #expect(try #require(lexicon.idioms(containing: "munt").first).wiktionaryTitle.isEmpty)
        #expect(lexicon.idioms(containing: "fiets").isEmpty)
        #expect(lexicon.idioms(containing: "").isEmpty)
    }

    @Test func databasesWithoutIdiomTablesStillOpen() throws {
        let (lexicon, _) = try makeLexicon(extraSQL: "DROP TABLE idiom_key; DROP TABLE idiom;")
        #expect(lexicon.idioms(containing: "maken").isEmpty)
        #expect(!lexicon.entries(lemma: "huis").isEmpty)
    }

    // MARK: - The bundled database

    @Test func bundledLexiconOpensAndHasData() throws {
        guard let lexicon = SQLiteLexicon.bundled() else {
            try Test.cancel("lexicon.sqlite isn't in the app bundle.")
        }
        #expect(lexicon.metadata["schema_version"] == "2")
        #expect(!lexicon.sources.isEmpty)
        let huis = try #require(lexicon.entries(lemma: "huis").first { $0.pos == .noun })
        #expect(huis.articles.first == .het)
        #expect(lexicon.analyses(of: "huizen").contains { $0.entry.lemma == "huis" })
    }

    @Test func bundledLexiconHasIdioms() throws {
        guard let lexicon = SQLiteLexicon.bundled() else {
            try Test.cancel("lexicon.sqlite isn't in the app bundle.")
        }
        let maken = lexicon.idioms(containing: "maken").map(\.phrase)
        #expect(maken.contains("te maken hebben"), "\(maken)")
        #expect(lexicon.idioms(containing: "wensen").map(\.phrase).contains("te wensen overlaten"))
        #expect(lexicon.idioms(containing: "wens").map(\.phrase).contains("te wensen overlaten"))
        let overlaten = try #require(lexicon.idioms(containing: "wensen").first { $0.phrase == "te wensen overlaten" })
        #expect(overlaten.verbLemma == "overlaten")
        #expect(!overlaten.gloss.isEmpty)
        #expect(lexicon.idioms(containing: "tuin").map(\.phrase).contains("om de tuin leiden"))
        #expect(lexicon.idioms(containing: "munt").map(\.phrase).contains("munt slaan uit"))
    }

    /// The file under an open connection is replaced (the Simulator does this to installed apps):
    /// lookups must recover by reopening, not report every word as unknown.
    @Test func recoversWhenTheFileIsReplaced() throws {
        let (lexicon, url) = try makeLexicon()
        let before = lexicon.analyses(of: "huizen")
        #expect(!before.isEmpty)

        // Replace the file with an identical copy (a new inode at the same path).
        let copy = url.deletingLastPathComponent().appending(path: "replacement.sqlite")
        try FileManager.default.copyItem(at: url, to: copy)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: copy)

        // A word not yet cached forces a real query on the old connection.
        #expect(!lexicon.analyses(of: "huis").isEmpty, "Lookups recover after the file is replaced")
        #expect(lexicon.entries(lemma: "huis").first?.lemma == "huis")
    }
}
