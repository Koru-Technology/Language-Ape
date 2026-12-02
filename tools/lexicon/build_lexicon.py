#!/usr/bin/env python3
# Language Ape — Dutch lexicon builder.
# Copyright (C) 2026 Koru Technology
#
# This program is free software: you can redistribute it and/or modify it under the terms of the
# GNU Affero General Public License as published by the Free Software Foundation, either version 3
# of the License, or (at your option) any later version. See LICENSE in the repository root.
#
# The database this script produces is a separate work licensed CC BY-SA 4.0, because it is
# derived from Wiktionary, Open Dutch WordNet and OpenSubtitles frequency data (see SOURCES).
"""Build LanguageApe/Resources/Lexicon/lexicon.sqlite from pinned open-data snapshots.

Usage:
    python3 tools/lexicon/build_lexicon.py [--inputs build/lexicon-inputs] [--output PATH] [--download]

Python 3.9+, standard library only. Output is deterministic for the same inputs.
See tools/lexicon/README.md for the refresh procedure and tools/lexicon/schema.sql for the schema.
"""

import argparse
import collections
import csv
import gzip
import json
import math
import os
import re
import shutil
import sqlite3
import sys
import tempfile
import unicodedata
import urllib.request

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
HERE = os.path.dirname(os.path.abspath(__file__))
SCHEMA = os.path.join(HERE, "schema.sql")
EXCEPTIONS = os.path.join(HERE, "exceptions.tsv")
DISAGREEMENTS = os.path.join(HERE, "review", "disagreements.tsv")
DEFAULT_INPUTS = os.path.join(REPO, "build", "lexicon-inputs")
DEFAULT_OUTPUT = os.path.join(REPO, "LanguageApe", "Resources", "Lexicon", "lexicon.sqlite")
SIZE_BUDGET = 25 * 1024 * 1024
SCHEMA_VERSION = "2"

# Pinned inputs. `version` is the snapshot the committed database was built from; bump it (and
# re-run with --download) when refreshing. `file` is the name inside --inputs.
#
# The kaikki Dutch-only English-Wiktionary file is marked deprecated by kaikki.org. When it
# disappears, download the all-language raw extract instead
# (https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz, ~2.9 GB) and produce nl_en.jsonl with:
#     gzip -dc raw-wiktextract-data.jsonl.gz | grep '"lang_code": "nl"' > nl_en.jsonl
# (then filter exactly with lang_code == "nl"; this script re-checks lang_code on every line).
SOURCES = [
    {
        "key": "wiktionary_en",
        "file": "nl_en.jsonl",
        "name": "Wiktionary (English edition), Dutch entries, via Wiktextract / kaikki.org",
        "url": "https://kaikki.org/dictionary/Dutch/kaikki.org-dictionary-Dutch.jsonl",
        "version": "enwiktionary dump 2026-10-01, extracted 2026-10-30",
        "license": "CC BY-SA 4.0",
        "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
        "attribution": "© Wiktionary contributors (https://en.wiktionary.org). Extraction: Wiktextract by Tatu Ylonen (kaikki.org).",
        "modification_note": "Dutch entries filtered, normalised (lemmas, articles, inflections, short glosses) and converted to SQLite by Language Ape.",
    },
    {
        "key": "wiktionary_nl",
        "file": "nlw.jsonl.gz",
        "name": "WikiWoordenboek (Dutch-language Wiktionary), via Wiktextract / kaikki.org",
        "url": "https://kaikki.org/nlwiktionary/raw-wiktextract-data.jsonl.gz",
        "version": "nlwiktionary dump 2026-10-01, extracted 2026-11-02",
        "license": "CC BY-SA 4.0",
        "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
        "attribution": "© WikiWoordenboek contributors (https://nl.wiktionary.org). Extraction: Wiktextract (kaikki.org).",
        "modification_note": "Only verb auxiliaries (hebben/zijn) and separable/inseparable verb categories are used.",
    },
    {
        "key": "odwn",
        "file": "odwn.xml.gz",
        "name": "Open Dutch WordNet 1.4",
        "url": "https://github.com/cltl/OpenDutchWordnet",
        "version": "1.4",
        "license": "CC BY-SA 4.0",
        "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
        "attribution": "Open Dutch WordNet, Marten Postma, Emiel van Miltenburg, Roxane Segers, Anneleen Schoen and Piek Vossen (VU Amsterdam).",
        "modification_note": "Only noun articles, verb separability and auxiliaries are used, to fill gaps.",
    },
    {
        "key": "frequency",
        "file": "nl_full.txt",
        "name": "FrequencyWords (OpenSubtitles 2018), Dutch",
        "url": "https://raw.githubusercontent.com/hermitdave/FrequencyWords/master/content/2018/nl/nl_full.txt",
        "version": "2018",
        "license": "CC BY-SA 4.0",
        "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
        "attribution": "FrequencyWords by Hermit Dave, built from OpenSubtitles 2018 (opensubtitles.org) via OPUS.",
        "modification_note": "Word counts converted to Zipf frequencies summed per lemma.",
    },
    {
        "key": "wikidata",
        "file": "wikidata_nl.jsonl",
        "name": "Wikidata Lexemes (Dutch)",
        "url": "https://dumps.wikimedia.org/wikidatawiki/entities/latest-lexemes.json.gz",
        "version": "2026-12-02",
        "license": "CC0 1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "attribution": "Wikidata contributors (https://www.wikidata.org).",
        "modification_note": "Used only to cross-check noun genders at build time; no data is copied.",
    },
]

POS_MAP = {
    "noun": "noun", "verb": "verb", "adj": "adj", "adv": "adv", "pron": "pron", "det": "det",
    "article": "det", "prep": "prep", "circumpos": "prep", "postp": "prep", "conj": "conj",
    "num": "num", "intj": "intj", "name": "name", "particle": "particle", "contraction": "other",
}

# Separable-verb particles (adverbs/prepositions that split off in main clauses).
PARTICLES = sorted("""aan achter achterna af bij binnen boven buiten door heen in langs mee na neer om onder op
over rond samen terug thuis toe tegen tussen uit voor voorbij vooruit weg weer dicht open vast los
kapot schoon klaar goed fijn stil teleur gade plaats deel""".split(), key=lambda p: (-len(p), p))

# Tags that mark non-standard variants we don't index as forms.
SKIP_TAGS = {"archaic", "Flanders", "colloquial", "majestic", "dialectal", "obsolete", "rare",
             "nonstandard", "dated", "misspelling", "alternative", "table-tags", "inflection-template",
             "class", "gerund"}

ARTICLE_RULES = [
    # (id, glob, article, description)
    ("diminutive-je", "*je", "het", "Diminutives (words ending in -je) are always het."),
    ("diminutive-tje", "*tje", "het", "Diminutives ending in -tje are always het."),
    ("diminutive-pje", "*pje", "het", "Diminutives ending in -pje are always het."),
    ("diminutive-etje", "*etje", "het", "Diminutives ending in -etje are always het."),
    ("suffix-heid", "*heid", "de", "Nouns ending in -heid take de."),
    ("suffix-ing", "*ing", "de", "Nouns ending in -ing take de."),
    ("suffix-teit", "*teit", "de", "Nouns ending in -teit take de."),
    ("suffix-nis", "*nis", "de", "Nouns ending in -nis usually take de."),
    ("suffix-ie", "*ie", "de", "Nouns ending in -ie usually take de."),
    ("suffix-isme", "*isme", "het", "Nouns ending in -isme take het."),
    ("suffix-um", "*um", "het", "Nouns ending in -um usually take het."),
    ("suffix-ment", "*ment", "het", "Nouns ending in -ment usually take het."),
    ("suffix-sel", "*sel", "het", "Nouns ending in -sel usually take het."),
    ("prefix-ge", "ge*", "het", "Nouns starting with ge- usually take het."),
]


def norm(s):
    return unicodedata.normalize("NFC", s.strip().lower())


def die(msg):
    print("error: " + msg, file=sys.stderr)
    sys.exit(1)


# ---------------------------------------------------------------------------------------------
# Downloads


def download(inputs):
    os.makedirs(inputs, exist_ok=True)
    for src in SOURCES:
        dest = os.path.join(inputs, src["file"])
        if src["key"] == "wikidata":
            # The full lexeme dump is ~700 MB; keep only Dutch (Q7411) lexemes.
            print("downloading %s (filtering to Dutch) ..." % src["url"])
            with urllib.request.urlopen(src["url"]) as resp, gzip.open(resp, "rt") as dump, \
                    open(dest, "w", encoding="utf-8") as out:
                for line in dump:
                    line = line.strip().rstrip(",")
                    if line.startswith("{") and '"language":"Q7411"' in line.replace(" ", ""):
                        out.write(line + "\n")
            continue
        print("downloading %s ..." % src["url"])
        urllib.request.urlretrieve(src["url"], dest)


# ---------------------------------------------------------------------------------------------
# Frequency


def load_frequency(path):
    counts = {}
    total = 0
    with open(path, encoding="utf-8") as f:
        for line in f:
            parts = line.rsplit(" ", 1)
            if len(parts) != 2:
                continue
            word, count = parts[0], parts[1]
            try:
                n = int(count)
            except ValueError:
                continue
            key = norm(word)
            counts[key] = counts.get(key, 0) + n
            total += n
    return counts, total


def zipf(count, total):
    if count <= 0 or total <= 0:
        return 0.0
    return round(math.log10(count / total * 1e9), 3)


# ---------------------------------------------------------------------------------------------
# English Wiktionary (core)


def sense_is_form_of(sense):
    tags = set(sense.get("tags", []))
    if "pronominal" in tags:
        return False   # pronominal adverbs (daarna, waarin) are words in their own right
    return "form-of" in tags or "alt-of" in tags or bool(sense.get("form_of")) or bool(sense.get("alt_of"))


def articles_from_gender_codes(codes):
    out = []
    for code in codes:
        code = code.strip()
        if code in ("m", "f", "c", "mf", "mfbysense", "p"):
            art = "de"
        elif code == "n":
            art = "het"
        else:
            continue
        if art not in out:
            out.append(art)
    return out


def noun_articles(entry):
    for head in entry.get("head_templates", []):
        name, args = head.get("name"), head.get("args", {})
        if name in ("nl-noun", "nl-noun-adj"):
            arts = articles_from_gender_codes(re.split(r"[,/ ]+", args.get("1", "")))
            if arts:
                return arts
        if name in ("nl-noun-dim", "nl-noun-dim-tant"):
            # Diminutives, including words that only exist as one ("meisje"), are neuter.
            return ["het"]
    # Fall back to gender tags on senses (in order of first appearance).
    out = []
    for sense in entry.get("senses", []):
        for tag in sense.get("tags", []):
            art = {"masculine": "de", "feminine": "de", "common": "de", "neuter": "het"}.get(tag)
            if art and art not in out:
                out.append(art)
    return out


# --- idioms ----------------------------------------------------------------------------------
# Multiword entries kept as idioms: verb idioms ("te maken hebben"), fixed expressions
# ("tot nu toe", "in plaats van") and set phrases. Names, nouns and proverbs are left out.
IDIOM_POS = {"verb", "phrase", "prep_phrase", "adj", "adv", "intj", "prep", "conj", "det", "postp"}
IDIOM_MAX_WORDS = 6
# Not indexed in idiom_key: too common or placeholders ("iemand om de tuin leiden").
IDIOM_FUNCTION_WORDS = set("""te de het een 't 'n met van op in aan uit voor door om tot naar bij er zich
over onder tegen na af toe mee iemand iemands iets ergens niets niet geen wat die dat dit deze als en of
maar zo ook nog al wel je jezelf zijn hun haar mijn ons onze uw jouw hem ze ik jij hij wij we jullie u men
ten ter eens""".split())
IDIOM_SKIP_GLOSS = re.compile(
    r"^(?:(?:alternative|archaic|obsolete|dated|nonstandard|rare|eye dialect|informal) )*"
    r"(?:form|spelling|letter-case form) of\b|^misspelling of\b|^abbreviation of\b|^initialism of\b"
    r"|^synonym of\b|^clipping of\b|^contraction of\b", re.IGNORECASE)
IDIOM_WORD_RE = re.compile(r"^[^\W\d_]+(?:['’\-][^\W\d_]+)*$")


def parse_idioms(path):
    """Dutch multiword entries from the English-Wiktionary extract: {phrase: {"pos": set, "glosses": list}}."""
    found = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            entry = json.loads(line)
            if entry.get("lang_code") != "nl" or entry.get("pos") not in IDIOM_POS:
                continue
            phrase = re.sub(r"\s+", " ", (entry.get("word") or "").strip())
            words = phrase.split(" ")
            if len(words) < 2 or len(words) > IDIOM_MAX_WORDS:
                continue
            if not all(IDIOM_WORD_RE.match(w) for w in words):
                continue
            glosses = []
            senses = [sn for sn in entry.get("senses", []) if not sense_is_form_of(sn) and sn.get("glosses")]
            if senses and all(set(sn.get("tags", [])) & {"obsolete", "archaic"} for sn in senses):
                continue
            for sense in senses:
                text = re.sub(r"\s+", " ", sense["glosses"][-1]).strip().rstrip(".")
                if len(text) > 1 and text[0].isupper() and text[1].islower():
                    text = text[0].lower() + text[1:]   # "To get out of hand." -> "to get out of hand"
                if not text or IDIOM_SKIP_GLOSS.search(text):
                    continue
                if text not in glosses:
                    glosses.append(text)
            if not glosses:
                continue
            item = found.setdefault(phrase, {"pos": set(), "glosses": []})
            item["pos"].add(entry["pos"])
            for g in glosses:
                if g not in item["glosses"]:
                    item["glosses"].append(g)
    return found


def build_idioms(raw, extra, lemmas, form_rows, freq, total):
    """Rows for `idiom` and `idiom_key`. `extra` holds curated idioms missing from Wiktionary."""
    verb_infinitives = {norm(r["word"]) for r in lemmas if r["pos"] == "verb"}
    lemma_word = {r["id"]: norm(r["word"]) for r in lemmas if r["pos"] != "name"}
    form_to_lemmas = collections.defaultdict(set)
    for form, lid, _ in form_rows:
        if lid in lemma_word:
            form_to_lemmas[form].add(lemma_word[lid])
    items = []
    for phrase, item in raw.items():
        items.append((phrase, item["pos"], item["glosses"], phrase))
    for phrase, pos, gloss in extra:
        if phrase not in raw:
            items.append((phrase, {pos}, [gloss], ""))
    idiom_rows, key_rows = [], set()
    for i, (phrase, pos_set, glosses, title) in enumerate(sorted(items, key=lambda x: (norm(x[0]), x[0])), start=1):
        words = [norm(w) for w in phrase.split(" ")]
        verb = None
        if "verb" in pos_set:
            for j in range(len(words) - 1, -1, -1):
                if words[j] in verb_infinitives and not (j > 0 and words[j - 1] == "te"):
                    verb = words[j]
                    break
        gloss = "; ".join(glosses[:3])
        if len(gloss) > 120:
            gloss = gloss[:119].rsplit(" ", 1)[0].rstrip(";,: ") + "…"
        content = [w for w in words if w not in IDIOM_FUNCTION_WORDS]
        frequency = min((zipf(freq.get(w, 0), total) for w in content), default=0.0)
        idiom_rows.append((i, phrase, verb, " ".join(words), gloss, frequency, title))
        for w in content:
            key_rows.add((w, i))
            for lemma in form_to_lemmas.get(w, ()):
                key_rows.add((lemma, i))
    return idiom_rows, sorted(key_rows)


def short_gloss(entry):
    glosses = []
    for sense in entry.get("senses", []):
        if sense_is_form_of(sense):
            continue
        tags = set(sense.get("tags", []))
        if tags & {"obsolete", "archaic"} and glosses:
            continue
        g = sense.get("glosses") or []
        if not g:
            continue
        text = re.sub(r"\s+", " ", g[-1]).strip()
        text = re.sub(r"^pronominal adverb form of ", "", text)
        if text and text not in glosses:
            glosses.append(text)
        if len(glosses) == 3:
            break
    joined = "; ".join(glosses)
    if len(joined) > 120:
        joined = joined[:119].rsplit(" ", 1)[0].rstrip(";,: ") + "…"
    return joined or None


def verb_feats(tags):
    t = set(tags)
    if t & SKIP_TAGS:
        return None
    if "infinitive" in t:
        return "infinitive"
    if "participle" in t:
        return "past participle" if "past" in t else "present participle" if "present" in t else None
    if "imperative" in t:
        return "imperative" if "plural" not in t else None
    if "subjunctive" in t:
        return "subjunctive"
    if "past" in t:
        return "past plural" if "plural" in t else "past singular" if "singular" in t else None
    if "present" in t:
        if "plural" in t:
            return "present plural"
        if "first-person" in t:
            return "present 1sg"
        if "second-person" in t:
            return "present 2sg"
        if "third-person" in t:
            return "present 3sg"
    return None


def adj_feats(tags, form, lemma):
    t = set(tags)
    if t & SKIP_TAGS or "adverbial" in t or "predicative" in t:
        return None
    if "partitive" in t:
        return "partitive"
    degree = "comparative" if "comparative" in t else "superlative" if "superlative" in t else ""
    inflected = form.endswith("e") and form != lemma
    if degree:
        return ("inflected " + degree) if (inflected and degree != "superlative") or (degree == "superlative" and form.endswith("ste")) else degree
    if inflected:
        return "inflected"
    return None


def noun_form_feats(tags):
    t = set(tags)
    if t & SKIP_TAGS:
        return None
    if "diminutive" in t:
        return "diminutive plural" if "plural" in t else "diminutive"
    if "plural" in t:
        return "plural"
    return None


def is_form_head(entry):
    """An entry whose headword line says it's an inflected form ("verb form", "noun form")."""
    for head in entry.get("head_templates", []):
        if head.get("name") == "head":
            kind = head.get("args", {}).get("2", "")
            if kind.endswith(" form") or kind.endswith(" forms") or kind in ("past participle", "present participle"):
                return True
        if head.get("name") == "nl-past-ptc":
            return True
    return False


def gloss_tags(gloss):
    """Tags from an untagged inflection gloss ("second/third-person singular ... present ... of X")."""
    g = gloss.lower()
    tags = []
    for word, tag in (("past participle", "participle past"), ("present participle", "participle present"),
                      ("infinitive", "infinitive"), ("imperative", "imperative"), ("plural", "plural"),
                      ("singular", "singular"), ("past", "past"), ("present", "present"),
                      ("first-person", "first-person"), ("third-person", "third-person"),
                      ("second", "second-person"), ("diminutive", "diminutive"),
                      ("comparative", "comparative"), ("superlative", "superlative")):
        if word in g:
            tags.extend(tag.split())
    if "participle" in tags:
        tags = [t for t in tags if t in ("participle", "past", "present")]
    return tags


def separable_particle_from_categories(entry):
    for sense in entry.get("senses", []):
        for cat in sense.get("categories", []):
            name = cat["name"] if isinstance(cat, dict) else cat
            m = re.match(r"Dutch separable verbs with (\S+)$", name)
            if m:
                return m.group(1)
    for cat in entry.get("categories", []):
        name = cat["name"] if isinstance(cat, dict) else cat
        m = re.match(r"Dutch separable verbs with (\S+)$", name)
        if m:
            return m.group(1)
    return None


def table_tags(entry):
    for form in entry.get("forms", []):
        if "table-tags" in form.get("tags", []):
            return form["form"].split()
    return []


def parse_english(path):
    """Return (lemmas, form_of) from the English-Wiktionary Dutch extract."""
    lemmas = []
    form_of = []  # (form, base word, pos, feats)
    order = 0
    with open(path, encoding="utf-8") as f:
        for line in f:
            entry = json.loads(line)
            if entry.get("lang_code") != "nl":
                continue
            pos = POS_MAP.get(entry.get("pos"))
            word = (entry.get("word") or "").strip()
            if not pos or not word or " " in word:
                continue
            senses = entry.get("senses", [])
            form_head = is_form_head(entry)
            real = [] if form_head else [s for s in senses if not sense_is_form_of(s)]
            if real and all(set(s.get("tags", [])) & {"obsolete", "archaic"} for s in real):
                continue   # only obsolete senses: not useful to a learner, and it hijacks common forms
            if not real:
                if form_head:
                    fixed = []
                    for sense in senses:
                        gloss = " ".join(sense.get("glosses") or [])
                        if not sense.get("form_of"):
                            m = re.search(r"\bof (\S+)$", gloss)
                            if m:
                                sense = dict(sense, form_of=[{"word": m.group(1)}])
                        if sense.get("form_of") and not (set(sense.get("tags") or []) - {"form-of"}):
                            sense = dict(sense, tags=gloss_tags(gloss))
                        fixed.append(sense)
                    senses = fixed
                for sense in senses:
                    tags = sense.get("tags", [])
                    is_variant = bool(sense.get("alt_of")) or bool(set(tags) & {"alternative", "unstressed", "contraction"})
                    for base in (sense.get("form_of") or []) + (sense.get("alt_of") or []):
                        b = (base.get("word") or "").strip()
                        if not b or " " in b:
                            continue
                        if is_variant:
                            feats = "variant"
                        elif pos == "verb":
                            # Attributive participles ("komende" of "komend") are resolved through
                            # their base form below, which supplies the real features.
                            feats = verb_feats(tags) or ("inflected" if "participle" in tags else None)
                        elif pos == "noun":
                            feats = noun_form_feats(tags)
                        elif pos == "adj":
                            feats = adj_feats(tags, word, b)
                        elif pos in ("det", "pron", "num", "adv"):
                            feats = "inflected" if set(tags) & {"attributive", "plural", "singular", "definite",
                                                               "neuter", "masculine", "feminine", "nominative",
                                                               "predicative", "partitive"} else "variant"
                        else:
                            feats = None
                        if feats:
                            form_of.append((word, b, pos, feats))
                continue
            order += 1
            rec = {
                "word": word, "pos": pos, "etym": entry.get("etymology_number") or 0, "order": order,
                "articles": [], "plural": None, "diminutive": None, "particle": None, "base_verb": None,
                "aux": [], "past_sg": None, "past_pl": None, "past_ptc": None, "verb_class": None,
                "gloss": short_gloss(entry), "forms": [],
            }
            low = norm(word)
            if pos in ("noun", "name"):
                if pos == "noun":
                    rec["articles"] = noun_articles(entry)
                for form in entry.get("forms", []):
                    text = form.get("form", "").strip()
                    feats = noun_form_feats(form.get("tags", []))
                    if not text or " " in text or not feats:
                        continue
                    rec["forms"].append((norm(text), feats))
                    if feats == "plural" and rec["plural"] is None:
                        rec["plural"] = text
                    if feats == "diminutive" and rec["diminutive"] is None:
                        rec["diminutive"] = text
                if rec["diminutive"] and not any(f == "diminutive plural" for _, f in rec["forms"]):
                    rec["forms"].append((norm(rec["diminutive"] + "s"), "diminutive plural"))
            elif pos == "verb":
                tt = table_tags(entry)
                if "separable" in tt or separable_particle_from_categories(entry):
                    rec["particle"] = separable_particle_from_categories(entry)
                strong, weak = "strong" in tt, "weak" in tt
                if "irregular" in tt:
                    rec["verb_class"] = "irregular"
                elif strong and weak:
                    rec["verb_class"] = "mixed"
                elif strong:
                    rec["verb_class"] = "strong"
                elif weak:
                    rec["verb_class"] = "weak"
                rec["separable_table"] = "separable" in tt
                main_clause = {}
                for form in entry.get("forms", []):
                    text = form.get("form", "").strip()
                    tags = form.get("tags", [])
                    if not text or set(tags) & SKIP_TAGS:
                        continue
                    feats = verb_feats(tags)
                    if not feats:
                        continue
                    if " " in text:
                        # Main-clause split form of a separable verb ("belde op"): keep the verb part
                        # for the principal parts, but don't index it as a form of this verb.
                        if "main-clause" in tags:
                            main_clause.setdefault(feats, text.split(" ", 1)[0])
                        continue
                    rec["forms"].append((norm(text), feats))
                    if feats == "past participle" and rec["past_ptc"] is None:
                        rec["past_ptc"] = text
                    if feats == "past singular" and rec["past_sg"] is None and "third-person" in tags:
                        rec["past_sg"] = text
                    if feats == "past plural" and rec["past_pl"] is None:
                        rec["past_pl"] = text
                if rec["particle"] or rec["separable_table"]:
                    # Separable: principal parts from the main clause, without the particle.
                    rec["past_sg"] = main_clause.get("past singular", rec["past_sg"])
                    rec["past_pl"] = main_clause.get("past plural", rec["past_pl"])
            elif pos == "adj":
                for form in entry.get("forms", []):
                    text = form.get("form", "").strip()
                    if not text or " " in text:
                        continue
                    feats = adj_feats(form.get("tags", []), text, word)
                    if feats:
                        rec["forms"].append((norm(text), feats))
            lemmas.append(rec)
    return lemmas, form_of


# ---------------------------------------------------------------------------------------------
# Dutch Wiktionary (auxiliaries, separability)


def parse_dutch_edition(path):
    aux = {}
    separable = set()
    inseparable = set()
    past = {}
    with gzip.open(path, "rt", encoding="utf-8") as f:
        for line in f:
            if '"lang_code": "nl"' not in line or '"pos": "verb"' not in line:
                continue
            entry = json.loads(line)
            if entry.get("lang_code") != "nl" or entry.get("pos") != "verb":
                continue
            word = norm(entry.get("word", ""))
            if not word or " " in word:
                continue
            cats = entry.get("categories", [])
            if "Scheidbaar werkwoord in het Nederlands" in cats:
                separable.add(word)
            if "Onscheidbaar werkwoord in het Nederlands" in cats:
                inseparable.add(word)
            found = []
            for form in entry.get("forms", []):
                tags = set(form.get("tags", []))
                text = form.get("form", "")
                if {"perfect", "infinitive", "present", "short-form"} <= tags:
                    first = text.split(" ", 1)[0]
                    if first in ("hebben", "zijn") and first not in found:
                        found.append(first)
                if tags == {"past"} and word not in past:
                    past[word] = text
            if found:
                prev = aux.setdefault(word, [])
                for a in found:
                    if a not in prev:
                        prev.append(a)
    return aux, separable, inseparable, past


# ---------------------------------------------------------------------------------------------
# Open Dutch WordNet


def parse_odwn(path):
    articles = collections.defaultdict(list)
    separable = set()
    aux = collections.defaultdict(list)
    entry_re = re.compile(r'<LexicalEntry [^>]*partOfSpeech="(noun|verb)"[^>]*>(.*?)</LexicalEntry>', re.S)
    with gzip.open(path, "rt", encoding="utf-8") as f:
        data = f.read()
    for m in entry_re.finditer(data):
        pos, body = m.group(1), m.group(2)
        lm = re.search(r'<Lemma writtenForm="([^"]+)"', body)
        if not lm:
            continue
        word = norm(lm.group(1).replace("&amp;", "&"))
        if pos == "noun":
            # Singular forms only: ODWN lists plurals too, and plurals always take "de".
            for art in re.findall(r'<WordForm [^>]*grammaticalNumber="singular"[^>]*article="([^"]*)"', body):
                for a in art.split("/"):
                    if a in ("de", "het") and a not in articles[word]:
                        articles[word].append(a)
        else:
            if 'separability="separable"' in body:
                separable.add(word)
            for a in re.findall(r'auxiliary="([^"]+)"', body):
                for x in re.split(r"[ /,]+", a):
                    if x in ("hebben", "zijn") and x not in aux[word]:
                        aux[word].append(x)
    return dict(articles), separable, dict(aux)


# ---------------------------------------------------------------------------------------------
# Wikidata (cross-check only)

WIKIDATA_GENDER = {
    "Q499327": "de",      # masculine
    "Q1775415": "de",     # feminine
    "Q1305037": "de",     # common gender
    "Q64448167": "de",    # Dutch f/m shift (feminine in Belgium, masculine in the Netherlands)
    "Q1775461": "het",    # neuter
}


def parse_wikidata(path):
    genders = collections.defaultdict(set)
    with open(path, encoding="utf-8") as f:
        for line in f:
            d = json.loads(line)
            if d.get("lexicalCategory") != "Q1084":
                continue
            lemma = (d.get("lemmas", {}).get("nl") or {}).get("value")
            if not lemma:
                continue
            arts = set()
            for claim in d.get("claims", {}).get("P5185", []):
                qid = claim.get("mainsnak", {}).get("datavalue", {}).get("value", {}).get("id")
                if qid in WIKIDATA_GENDER:
                    arts.add(WIKIDATA_GENDER[qid])
            if arts:
                genders[norm(lemma)] |= arts
    return genders


# ---------------------------------------------------------------------------------------------
# Exceptions (human-reviewed overrides)


def load_exceptions():
    rows = []
    if not os.path.exists(EXCEPTIONS):
        return rows
    with open(EXCEPTIONS, encoding="utf-8") as f:
        for line in f:
            if not line.strip() or line.startswith("#"):
                continue
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 4:
                continue
            rows.append({"lemma": parts[0], "pos": parts[1], "field": parts[2], "value": parts[3]})
    return rows


# ---------------------------------------------------------------------------------------------
# Build


def infer_particle(word, verb_words):
    for p in PARTICLES:
        if word.startswith(p) and len(word) > len(p) + 2 and word[len(p):] in verb_words:
            return p
    return None


def learn_suffix_rules(pairs):
    counts = collections.Counter()
    for form, lemma, pos in pairs:
        if form == lemma:
            continue
        i = 0
        while i < min(len(form), len(lemma)) and form[i] == lemma[i]:
            i += 1
        if i < 2:
            continue
        fs, ls = form[i:], lemma[i:]
        if not fs:
            continue
        counts[(fs, ls, pos)] += 1
        # One more character of context makes a more specific rule.
        if i >= 3:
            counts[(form[i - 1:], lemma[i - 1:], pos)] += 1
    rules = [(s, r, p, n) for (s, r, p), n in counts.items() if n >= 15 and len(s) <= 6]
    rules.sort(key=lambda x: (-len(x[0]), -x[3], x[0], x[1], x[2]))
    return rules


def build(args):
    inputs = args.inputs
    paths = {s["key"]: os.path.join(inputs, s["file"]) for s in SOURCES}
    for key in ("wiktionary_en", "frequency"):
        if not os.path.exists(paths[key]):
            die("missing input %s (run with --download)" % paths[key])

    print("reading frequency list ...")
    freq, total = load_frequency(paths["frequency"])
    print("reading English Wiktionary ...")
    lemmas, form_of = parse_english(paths["wiktionary_en"])
    used_sources = ["wiktionary_en", "frequency"]

    nl_aux, nl_sep, nl_insep, nl_past = {}, set(), set(), {}
    if os.path.exists(paths["wiktionary_nl"]) and not args.fast:
        print("reading Dutch Wiktionary ...")
        nl_aux, nl_sep, nl_insep, nl_past = parse_dutch_edition(paths["wiktionary_nl"])
        used_sources.append("wiktionary_nl")
    odwn_art, odwn_sep, odwn_aux = {}, set(), {}
    if os.path.exists(paths["odwn"]) and not args.fast:
        print("reading Open Dutch WordNet ...")
        odwn_art, odwn_sep, odwn_aux = parse_odwn(paths["odwn"])
        used_sources.append("odwn")
    wd = {}
    if os.path.exists(paths["wikidata"]) and not args.fast:
        print("reading Wikidata lexemes ...")
        wd = parse_wikidata(paths["wikidata"])
        used_sources.append("wikidata")

    verb_words = {norm(r["word"]) for r in lemmas if r["pos"] == "verb"}
    disagreements = []
    stats = collections.Counter()

    # --- merge per lemma -------------------------------------------------------------------
    for rec in lemmas:
        low = norm(rec["word"])
        if rec["pos"] == "noun":
            if not rec["articles"] and low in odwn_art:
                rec["articles"] = list(odwn_art[low])
                stats["articles from ODWN"] += 1
        elif rec["pos"] == "verb":
            separable = bool(rec["particle"] or rec.pop("separable_table", False) or low in nl_sep or low in odwn_sep)
            if low in nl_insep and not rec["particle"]:
                separable = False
            if separable:
                particle = rec["particle"] or infer_particle(low, verb_words)
                if particle and low.startswith(particle) and len(low) > len(particle):
                    rec["particle"] = particle
                    rec["base_verb"] = low[len(particle):]
                else:
                    rec["particle"] = None
            rec["aux"] = list(nl_aux.get(low) or odwn_aux.get(low) or [])
            if rec["past_sg"] is None and low in nl_past:
                past = nl_past[low].split(" ", 1)[0]
                rec["past_sg"] = past
    by_word = collections.defaultdict(list)
    for rec in lemmas:
        if rec["pos"] == "noun":
            by_word[norm(rec["word"])].append(rec)

    # Compound-head check: a compound takes its head's article (de rechter -> de strafrechter).
    # When the head AND Open Dutch WordNet both disagree with Wiktionary, two independent sources
    # agree, so the article is corrected automatically (and listed for review).
    def single_article(word):
        recs = by_word.get(word, [])
        arts = {tuple(r["articles"]) for r in recs if r["articles"]}
        return arts.pop()[0] if len(arts) == 1 and len(next(iter({tuple(r["articles"]) for r in recs if r["articles"]}))) == 1 else None

    for word, recs in sorted(by_word.items()):
        if len(recs) != 1 or len(recs[0]["articles"]) != 1:
            continue
        rec = recs[0]
        head, head_art = None, None
        for i in range(1, len(word) - 2):
            tail = word[i:]
            if len(tail) >= 3 and tail in by_word:
                art = single_article(tail)
                if art:
                    head, head_art = tail, art
                    break
        if not head or head_art == rec["articles"][0] or word.endswith("je"):
            continue
        odwn = odwn_art.get(word)
        note = "head %s=%s" % (head, head_art)
        if odwn == [head_art]:
            disagreements.append((rec["word"], "noun", "articles", rec["articles"][0],
                                  "auto-corrected to %s (%s, odwn=%s)" % (head_art, note, head_art)))
            rec["articles"] = [head_art]
            stats["articles auto-corrected (head + ODWN)"] += 1
        else:
            disagreements.append((rec["word"], "noun", "articles", rec["articles"][0], note))

    # Wikidata cross-check (nouns with a single entry only, to avoid homograph noise).
    for word, recs in sorted(by_word.items()):
        if len(recs) != 1 or word not in wd or not recs[0]["articles"]:
            continue
        ours, theirs = set(recs[0]["articles"]), wd[word]
        if ours != theirs:
            disagreements.append((recs[0]["word"], "noun", "articles", ",".join(recs[0]["articles"]),
                                  "wikidata=" + ",".join(sorted(theirs))))
    for word, recs in sorted(by_word.items()):
        if len(recs) == 1 and recs[0]["articles"] and word in odwn_art:
            ours, theirs = set(recs[0]["articles"]), set(odwn_art[word])
            if ours != theirs and not (theirs <= ours):
                disagreements.append((recs[0]["word"], "noun", "articles", ",".join(recs[0]["articles"]),
                                      "odwn=" + ",".join(odwn_art[word])))

    # --- exceptions ------------------------------------------------------------------------
    dropped = set()
    for ex in load_exceptions():
        for rec in lemmas:
            if rec["word"] == ex["lemma"] and rec["pos"] == ex["pos"]:
                field, value = ex["field"], ex["value"]
                if field == "drop":
                    dropped.add(id(rec))
                elif field == "articles":
                    rec["articles"] = [a for a in value.split(",") if a]
                elif field == "separable_particle":
                    rec["particle"] = value or None
                    rec["base_verb"] = norm(rec["word"])[len(value):] if value else None
                elif field == "auxiliary":
                    rec["aux"] = [a for a in value.split(",") if a]
                elif field == "add_form":
                    # value: "form|feats", e.g. "anderen|plural"
                    form, _, feats = value.partition("|")
                    rec["forms"] = list(rec["forms"]) + [(norm(form), feats)]
                stats["exceptions applied"] += 1
    lemmas = [r for r in lemmas if id(r) not in dropped]

    # --- ids, forms, frequency -------------------------------------------------------------
    lemmas.sort(key=lambda r: (norm(r["word"]), r["pos"], str(r["etym"]), r["order"]))
    form_rows = set()
    key_to_ids = collections.defaultdict(list)
    for i, rec in enumerate(lemmas, start=1):
        rec["id"] = i
        key_to_ids[(norm(rec["word"]), rec["pos"])].append(i)
        low = norm(rec["word"])
        form_rows.add((low, i, ""))
        for text, feats in rec["forms"]:
            if text == low and feats == "infinitive":
                continue
            form_rows.add((text, i, feats))
    # Link inflected/variant entries to their lemma. Variants may point at a lemma of another
    # part of speech (the pronoun "vele" -> the determiner "veel"), and a form may point at another
    # form ("komende" -> "komend" -> "komen"); both are resolved one step.
    ids_by_word = collections.defaultdict(list)
    for (w, _), ids in key_to_ids.items():
        ids_by_word[w].extend(ids)
    rows_by_form = collections.defaultdict(list)
    for f_, lid, feats in form_rows:
        rows_by_form[f_].append((lid, feats))
    for form, base, pos, feats in form_of:
        nf, nb = norm(form), norm(base)
        if nf == nb:
            continue
        targets = key_to_ids.get((nb, pos)) or (ids_by_word.get(nb) if feats == "variant" else None)
        if targets:
            for lid in targets:
                form_rows.add((nf, lid, feats))
            continue
        for lid, base_feats in rows_by_form.get(nb, []):
            if base_feats:
                form_rows.add((nf, lid, base_feats))
    # The "inflected" placeholder is only meaningful for determiners, pronouns and adjectives.
    verb_ids = {r["id"] for r in lemmas if r["pos"] == "verb"}
    form_rows = {row for row in form_rows if not (row[2] == "inflected" and row[1] in verb_ids)}
    # Lemma frequency. A form's count goes to the lemmas spelled exactly like it ("in" counts for the
    # preposition "in", not for the verb "innen" whose imperative is also "in"); a form that is no
    # lemma's spelling is split evenly between the lemmas it inflects. Proper names share lowercase
    # spellings with common words (Bent/bent) and the frequency list is lowercase, so names rank last.
    lemmas_by_spelling = collections.defaultdict(set)
    for rec in lemmas:
        if rec["pos"] != "name":
            lemmas_by_spelling[norm(rec["word"])].add(rec["id"])
    owners = collections.defaultdict(set)
    for form, lid, _ in form_rows:
        owners[form].add(lid)
    credit = collections.Counter()
    for form, lids in owners.items():
        count = freq.get(form, 0)
        if not count:
            continue
        exact = lemmas_by_spelling.get(form)
        targets = exact if exact else lids
        for lid in targets:
            credit[lid] += count / len(targets)
    for rec in lemmas:
        rec["frequency"] = 0.0 if rec["pos"] == "name" else zipf(credit[rec["id"]], total)

    # --- inseparable list --------------------------------------------------------------------
    # Only verbs that are never separable: some (doorbreken, doorgaan) have both readings.
    separable_words = {norm(r["word"]) for r in lemmas if r["pos"] == "verb" and r["particle"]}
    inseparable = sorted(w for w in nl_insep
                         if any(w.startswith(p) and len(w) > len(p) + 2 for p in PARTICLES)
                         and (w, "verb") in key_to_ids and w not in separable_words)

    # --- article rules ------------------------------------------------------------------------
    nouns = [r for r in lemmas if r["pos"] == "noun" and r["articles"]]
    rule_rows = []
    for rid, glob, art, desc in ARTICLE_RULES:
        prefix = glob.endswith("*")
        stem = glob.strip("*")
        matching = [r for r in nouns if (norm(r["word"]).startswith(stem) if prefix else norm(r["word"]).endswith(stem))
                    and len(norm(r["word"])) > len(stem) + 1]
        support = len(matching)
        hits = sum(1 for r in matching if art in r["articles"])
        precision = round(hits / support, 4) if support else 0.0
        rule_rows.append((rid, glob, art, precision, support, desc))

    # --- suffix rules ---------------------------------------------------------------------------
    pairs = []
    for rec in lemmas:
        if rec["pos"] in ("noun", "verb", "adj"):
            low = norm(rec["word"])
            for text, _ in rec["forms"]:
                pairs.append((text, low, rec["pos"]))
    suffix_rows = learn_suffix_rules(pairs)

    # --- idioms ---------------------------------------------------------------------------------
    print("reading idioms ...")
    extra_idioms = [(ex["lemma"], ex["pos"], ex["value"]) for ex in load_exceptions() if ex["field"] == "add_idiom"]
    idiom_rows, idiom_key_rows = build_idioms(parse_idioms(paths["wiktionary_en"]), extra_idioms,
                                              lemmas, form_rows, freq, total)

    # --- write -----------------------------------------------------------------------------------
    out = args.output
    os.makedirs(os.path.dirname(out), exist_ok=True)
    # Build in a temporary folder outside the app's sources, so Xcode never sees half-written files.
    tmp_dir = tempfile.mkdtemp(prefix="lexicon-build-")
    tmp = os.path.join(tmp_dir, "lexicon.sqlite")
    db = sqlite3.connect(tmp)
    with open(SCHEMA, encoding="utf-8") as f:
        db.executescript(f.read())
    for i, key in enumerate(used_sources, start=1):
        s = next(x for x in SOURCES if x["key"] == key)
        db.execute("INSERT INTO source VALUES (?,?,?,?,?,?,?,?)",
                   (i, s["name"], s["url"], s["version"], s["license"], s["license_url"],
                    s["attribution"], s["modification_note"]))
    db.executemany(
        "INSERT INTO lemma VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
        [(r["id"], r["word"], r["pos"], ",".join(r["articles"]) or None, r["plural"], r["diminutive"],
          r["particle"], r["base_verb"], ",".join(r["aux"]) or None, r["past_sg"], r["past_pl"],
          r["past_ptc"], r["verb_class"], r["gloss"], r["frequency"], r["word"]) for r in lemmas])
    db.executemany("INSERT INTO form VALUES (?,?,?)", sorted(form_rows))
    db.executemany("INSERT INTO inseparable_verb VALUES (?)", [(w,) for w in inseparable])
    db.executemany("INSERT INTO article_rule VALUES (?,?,?,?,?,?)", rule_rows)
    db.executemany("INSERT INTO suffix_rule VALUES (?,?,?,?)", suffix_rows)
    db.executemany("INSERT INTO idiom VALUES (?,?,?,?,?,?,?)", idiom_rows)
    db.executemany("INSERT INTO idiom_key VALUES (?,?)", idiom_key_rows)
    meta = {
        "schema_version": SCHEMA_VERSION,
        "generator": "tools/lexicon/build_lexicon.py",
        "license": "CC BY-SA 4.0",
        "lemma_count": str(len(lemmas)),
        "form_count": str(len(form_rows)),
        "idiom_count": str(len(idiom_rows)),
        "sources": ",".join(used_sources),
    }
    db.executemany("INSERT INTO meta VALUES (?,?)", sorted(meta.items()))
    db.commit()
    db.execute("VACUUM")
    db.close()
    shutil.move(tmp, out)
    shutil.rmtree(tmp_dir, ignore_errors=True)

    if not args.fast:
        os.makedirs(os.path.dirname(DISAGREEMENTS), exist_ok=True)
        with open(DISAGREEMENTS, "w", encoding="utf-8", newline="") as f:
            w = csv.writer(f, delimiter="\t", lineterminator="\n")
            w.writerow(["lemma", "pos", "field", "ours", "other"])
            for row in sorted(set(disagreements)):
                w.writerow(row)

    # --- report ---------------------------------------------------------------------------------
    size = os.path.getsize(out)
    pos_counts = collections.Counter(r["pos"] for r in lemmas)
    all_nouns = [r for r in lemmas if r["pos"] == "noun"]
    verbs = [r for r in lemmas if r["pos"] == "verb"]
    print("\n=== lexicon report ===")
    print("output:        %s" % out)
    print("size:          %.1f MB (budget %.0f MB)%s" % (size / 1048576, SIZE_BUDGET / 1048576,
                                                       "  OVER BUDGET" if size > SIZE_BUDGET else ""))
    print("lemmas:        %d  %s" % (len(lemmas), dict(pos_counts.most_common())))
    print("forms:         %d" % len(form_rows))
    print("nouns w/ article: %.1f%%  plural: %.1f%%  diminutive: %.1f%%" % (
        100 * sum(1 for r in all_nouns if r["articles"]) / max(len(all_nouns), 1),
        100 * sum(1 for r in all_nouns if r["plural"]) / max(len(all_nouns), 1),
        100 * sum(1 for r in all_nouns if r["diminutive"]) / max(len(all_nouns), 1)))
    print("verbs: separable %d, with auxiliary %d, with participle %d, with class %d (of %d)" % (
        sum(1 for r in verbs if r["particle"]), sum(1 for r in verbs if r["aux"]),
        sum(1 for r in verbs if r["past_ptc"]), sum(1 for r in verbs if r["verb_class"]), len(verbs)))
    print("inseparable verbs: %d   article rules: %d   suffix rules: %d" % (
        len(inseparable), len(rule_rows), len(suffix_rows)))
    print("idioms: %d (%d with a verb, %d curated)   idiom keys: %d" % (
        len(idiom_rows), sum(1 for r in idiom_rows if r[2]), sum(1 for r in idiom_rows if not r[6]),
        len(idiom_key_rows)))
    print("disagreements: %d (written to %s)" % (len(set(disagreements)), os.path.relpath(DISAGREEMENTS, REPO)))
    for k, v in sorted(stats.items()):
        print("%s: %d" % (k, v))
    for row in rule_rows:
        print("  rule %-16s %-6s %-4s precision %.3f support %d" % row[:5])
    if size > SIZE_BUDGET:
        sys.exit(2)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--inputs", default=DEFAULT_INPUTS)
    p.add_argument("--output", default=DEFAULT_OUTPUT)
    p.add_argument("--download", action="store_true", help="download the pinned inputs first")
    p.add_argument("--fast", action="store_true", help="English Wiktionary + frequency only (quick first build)")
    args = p.parse_args()
    if args.download:
        download(args.inputs)
    build(args)


if __name__ == "__main__":
    main()
