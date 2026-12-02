-- Language Ape Dutch lexicon, schema version 2 (v2 adds `idiom` and `idiom_key`).
-- Built by tools/lexicon/build_lexicon.py into LanguageApe/Resources/Lexicon/lexicon.sqlite.
-- The database is a separate work licensed CC BY-SA 4.0 (derived from Wiktionary and other
-- sources listed in the `source` table); the app code is AGPL-3.0.
--
-- Conventions
-- - `form.form` is lowercased and NFC-normalised. Lemma text keeps its dictionary casing.
-- - One `lemma` row per dictionary entry (word + part of speech + etymology), not per spelling:
--   homographs with different articles or meanings are separate rows (het school / de school).
-- - Split forms of separable verbs ("bel ... op") are NOT stored as forms of the separable verb;
--   the app's SeparableVerbDetector combines the base verb's forms with the particle. Joined forms
--   (opbellen, opbelt, opbelde, opgebeld) ARE stored.
-- - Multi-value text columns are comma-separated with the preferred value first ("de,het").

CREATE TABLE meta (
    key   TEXT PRIMARY KEY,   -- schema_version, built_at, generator, lemma_count, form_count, ...
    value TEXT NOT NULL
) WITHOUT ROWID;

CREATE TABLE source (
    id                INTEGER PRIMARY KEY,
    name              TEXT NOT NULL,      -- "Wiktionary (English edition, via Wiktextract/kaikki.org)"
    url               TEXT NOT NULL,
    version           TEXT NOT NULL,      -- dump/extraction date or release
    license           TEXT NOT NULL,      -- "CC BY-SA 4.0"
    license_url       TEXT NOT NULL,
    attribution       TEXT NOT NULL,      -- text to show in Credits ("© Wiktionary contributors")
    modification_note TEXT NOT NULL       -- "Extracted, filtered and converted to SQLite by Language Ape"
);

CREATE TABLE lemma (
    id                 INTEGER PRIMARY KEY,
    lemma              TEXT NOT NULL,     -- dictionary form, e.g. "huis", "opbellen"
    pos                TEXT NOT NULL,     -- noun verb adj adv pron det prep conj num intj name particle other
    articles           TEXT,              -- nouns: "de", "het", "de,het" (preferred first); NULL otherwise
    plural             TEXT,              -- nouns: preferred plural ("huizen"); others are in `form`
    diminutive         TEXT,              -- nouns: "huisje"
    separable_particle TEXT,              -- verbs: "op" for opbellen; NULL when not separable
    base_verb          TEXT,              -- verbs: "bellen" for opbellen
    auxiliary          TEXT,              -- verbs: "hebben", "zijn", "hebben,zijn"
    past_singular      TEXT,              -- verbs: "liep" (separable: joined "belde op" is stored as "belde")
    past_plural        TEXT,              -- verbs: "liepen"
    past_participle    TEXT,              -- verbs: "gelopen", "opgebeld"
    verb_class         TEXT,              -- verbs: "weak", "strong", "irregular", "mixed"
    gloss              TEXT,              -- short English gloss, senses joined with "; " (max ~120 chars)
    frequency          REAL NOT NULL DEFAULT 0, -- Zipf value (log10 occurrences per billion words), summed over forms
    wiktionary_title   TEXT NOT NULL      -- page title for the attribution link (en.wiktionary.org/wiki/<title>#Dutch)
);
CREATE INDEX lemma_by_text ON lemma (lemma);

CREATE TABLE form (
    form     TEXT NOT NULL,               -- lowercased, NFC
    lemma_id INTEGER NOT NULL REFERENCES lemma (id),
    feats    TEXT NOT NULL DEFAULT '',    -- see FEATS below; "" for the lemma itself
    PRIMARY KEY (form, lemma_id, feats)
) WITHOUT ROWID;
-- FEATS vocabulary (space-separated tokens, in this order where several apply):
--   nouns:  "plural" | "diminutive" | "diminutive plural"
--   verbs:  "infinitive" | "present 1sg" | "present 2sg" | "present 3sg" | "present plural"
--           | "past singular" | "past plural" | "past participle" | "present participle"
--           | "imperative" | "subjunctive"
--   adjectives: "inflected" | "comparative" | "superlative" | "partitive"
--   determiners/pronouns/numerals: "inflected" (welke -> welk, onze -> ons)
--   any part of speech: "variant" (unstressed or alternative form: ze -> zij, we -> wij,
--           gisteravond -> gisterenavond); added in schema v1 before first release

-- Words that look separable but are not ("voorkómen", "ondernemen", "overleggen"?): the
-- detector never splits these.
CREATE TABLE inseparable_verb (
    lemma TEXT PRIMARY KEY
) WITHOUT ROWID;

-- de/het rules of thumb with their precision measured over this lexicon's nouns.
CREATE TABLE article_rule (
    id          TEXT PRIMARY KEY,         -- "diminutive", "suffix-heid", "prefix-ge", ...
    pattern     TEXT NOT NULL,            -- "*je", "*heid", "ge*" (glob over the lowercased lemma)
    article     TEXT NOT NULL,            -- "de" or "het"
    precision   REAL NOT NULL,            -- share of matching nouns with that article (0...1)
    support     INTEGER NOT NULL,         -- number of matching nouns
    description TEXT NOT NULL             -- learner-facing: "Diminutives (-je) are always het."
) WITHOUT ROWID;

-- Fallback for words missing from `form`: learned suffix rewrites, most specific first.
-- "lopend" with (suffix "end", replacement "en", pos "verb") -> "lopen".
CREATE TABLE suffix_rule (
    suffix      TEXT NOT NULL,
    replacement TEXT NOT NULL,
    pos         TEXT NOT NULL,
    count       INTEGER NOT NULL,         -- how many lexicon forms support the rule
    PRIMARY KEY (suffix, replacement, pos)
) WITHOUT ROWID;

-- Dutch verb idioms and fixed expressions from Wiktionary's multiword entries:
-- "te wensen overlaten", "munt slaan uit", "te maken hebben met", "aan de orde stellen".
-- Used to show the idiom's meaning and to stop its words being misread as separable verbs.
CREATE TABLE idiom (
    id               INTEGER PRIMARY KEY,
    phrase           TEXT NOT NULL,       -- dictionary form, as on Wiktionary: "te maken hebben met"
    verb_lemma       TEXT,                -- the idiom's verb, if any: "hebben" (separable verbs as a whole: "overlaten")
    words            TEXT NOT NULL,       -- the phrase's words, lowercased, space-separated
    gloss            TEXT NOT NULL,       -- short English meaning, senses joined with "; "
    frequency        REAL NOT NULL DEFAULT 0, -- Zipf of the rarest content word (cheap proxy)
    wiktionary_title TEXT NOT NULL
);

-- Index from a content word's lemma to the idioms containing it (function words like te, de, met
-- are not indexed). "maken" -> te maken hebben met; "wensen"/"wens" -> te wensen overlaten.
CREATE TABLE idiom_key (
    lemma    TEXT NOT NULL,
    idiom_id INTEGER NOT NULL REFERENCES idiom (id),
    PRIMARY KEY (lemma, idiom_id)
) WITHOUT ROWID;
