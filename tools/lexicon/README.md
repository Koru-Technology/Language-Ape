# Dutch lexicon build

`build_lexicon.py` turns pinned open-data snapshots into
`LanguageApe/Resources/Lexicon/lexicon.sqlite` (schema: `schema.sql`). The script is AGPL-3.0;
the database it produces is CC BY-SA 4.0 (see `LanguageApe/Resources/Lexicon/README.md`).

## Rebuild

```sh
python3 tools/lexicon/build_lexicon.py --download   # fetch the pinned inputs into build/lexicon-inputs/, then build
python3 tools/lexicon/build_lexicon.py              # rebuild from inputs already downloaded
python3 tools/lexicon/build_lexicon.py --fast       # English Wiktionary + frequency only, for quick iteration
```

Python 3.9+, standard library only. The same inputs always produce a byte-identical database.
Each run prints a report: row counts, size against the 25 MB budget (the build fails above it),
article coverage, verb data coverage, rule precision, idiom counts and the number of cross-source
disagreements.

## Idioms (schema v2)

Dutch multiword entries from English Wiktionary (verb idioms like "te wensen overlaten", fixed
expressions like "tot nu toe" and "in plaats van") go into the `idiom` table, keyed in `idiom_key` by
the lemmas of their content words (function words such as te, de, met and placeholders such as
iemand and iets are not keys). Entries whose only senses are "form of"/"misspelling of" glosses are
skipped; names, nouns and proverbs are left out. `verb_lemma` is the last infinitive in the phrase
that isn't preceded by "te". To add a common idiom that Wiktionary lacks, add an `add_idiom` row to
`exceptions.tsv` with an English gloss you wrote yourself (never copy a dictionary's wording).

## Refresh (about quarterly)

1. Update `version` (and `url` if needed) for each entry in `SOURCES` in `build_lexicon.py`.
   - kaikki.org marks its Dutch-only English-Wiktionary file as deprecated. If it is gone, download
     the all-language raw extract (`https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz`,
     about 2.9 GB) and keep only Dutch: `gzip -dc raw-wiktextract-data.jsonl.gz | grep '"lang_code": "nl"' > build/lexicon-inputs/nl_en.jsonl`.
     The script re-checks `lang_code == "nl"` on every line.
   - The `--download` step filters the Wikidata lexeme dump (about 700 MB) to Dutch while streaming.
2. Run with `--download`, compare the report with the previous one, and run the app's tests
   (`scripts/test`, plus `scripts/test integration` for the lexicon accuracy test).
3. Re-check every source's licence; drop any source whose licence stops allowing redistribution.
4. Commit the new database, the script and `review/disagreements.tsv` together, and attach the
   database to the GitHub release.

## Reviewing disagreements

`review/disagreements.tsv` is regenerated on every full build. It lists nouns whose article differs
between English Wiktionary and another signal:

- `auto-corrected to X (head …, odwn=X)`: the compound's head noun and Open Dutch WordNet both
  disagreed with Wiktionary, so the build already used their article. Spot-check these.
- `head word=X`: only the compound head disagrees (the head guess can be wrong, e.g. boog+bal vs
  b+oogbal).
- `odwn=…` / `wikidata=…`: only that source disagrees. Wikidata's Dutch genders are sparse and noisy.

To fix an entry, add a row to `exceptions.tsv` (format documented at the top of that file) after
checking a reference such as woordenlijst.org. Look words up one at a time; never copy that site's
data in bulk (it is not openly licensed). Overrides are applied last, so they always win.
