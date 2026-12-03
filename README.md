# Language Ape

Learn Dutch by reading real text. Photograph a page of Dutch, and Language Ape turns it into a story you can read. Tap a word, or drag across a phrase, to see its translation, then save it to your word list.

Everything runs on your device with Apple's frameworks: Vision for text recognition, Translation for translation, and NaturalLanguage for splitting text into words. There's no account and no server, and your text never leaves the device.

**Platforms:** iOS 26+ and macOS 26+ (one SwiftUI multiplatform target)
**Language:** Dutch only, translated into your device language (English if your device is set to Dutch). The app needs Apple's Dutch translation pack and offers to download it on first launch.

## Building

Requirements: Xcode 26 or newer and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig   # set your DEVELOPMENT_TEAM
xcodegen generate
open LanguageApe.xcodeproj
```

The Xcode project is generated from `project.yml` and isn't checked in.

Tests:

```sh
scripts/test              # unit tests on macOS, a few seconds
scripts/test all          # everything on macOS and the iOS Simulator
scripts/test device       # everything on a connected iPhone, including real translation
```

See [TESTING.md](TESTING.md) for the test layers and how to add tests.

## iCloud sync
Stories, the Study List and the reading settings sync through the user's own iCloud account (CloudKit
container `iCloud.technology.koru.language-ape`). Page photos stay on the device that scanned them.
Builds signed without a team (`ADHOC_SIGNING=1`, CI) leave sync off.

Before the first TestFlight or App Store build, deploy the CloudKit schema to production in the
[CloudKit Console](https://icloud.developer.apple.com/) (Schema › Deploy Schema Changes). After that,
model changes must be additive only; see CONVENTIONS.md.

## Anki sync
The Mac app keeps the Study List and an Anki deck in step (Settings › Anki). Saved words become notes
of a "Language Ape (Dutch)" note type, translation and note edits go both ways, deletions go both
ways (a word deleted in the app suspends its cards rather than deleting them), and words that Anki
schedules 21 or more days apart count as known: they stop being highlighted while reading. Words
saved on an iPhone reach Anki through iCloud and the Mac.

It needs Anki desktop open on the Mac with the [AnkiConnect](https://ankiweb.net/shared/info/2055492159)
add-on (Tools › Add-ons › Get Add-ons, code `2055492159`). AnkiMobile gets the cards through AnkiWeb.
If AnkiConnect has an API key set, enter it under Settings › Anki › AnkiConnect.

## Project layout

```
LanguageApe/
  Models/      SwiftData models: Story, StoryPage, SavedWord, plus Dutch (language constants)
  Services/    OCR, tokenizing, Dutch word forms, translation, speech, app state, iCloud and Anki sync
  Views/       Library, Capture, Reader, Vocabulary, Onboarding, Setup (Dutch pack download)
  Support/     Cross-platform helpers
LanguageApeTests/              Fast unit tests (Swift Testing)
LanguageApeIntegrationTests/   Real OCR, import pipeline, real translation
LanguageApeUITests/            XCUITest flows against a seeded in-memory app
scripts/test                   Test runner used locally and in CI
```

See [CONVENTIONS.md](CONVENTIONS.md) for the architecture rules contributors follow.

## Dutch lexicon

The app ships a Dutch lexicon (`LanguageApe/Resources/Lexicon/lexicon.sqlite`, about 14 MB): base
forms, de/het, plurals, diminutives, verb forms, separable verbs and word frequency. It is built by
`tools/lexicon/build_lexicon.py` from Wiktionary (via Wiktextract/kaikki.org), Open Dutch WordNet and
OpenSubtitles word frequencies; see [tools/lexicon/README.md](tools/lexicon/README.md) to rebuild it.

The lexicon database is licensed separately from the code, under
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), with attribution to Wiktionary
contributors and the other sources listed in
[LanguageApe/Resources/Lexicon/README.md](LanguageApe/Resources/Lexicon/README.md).

## License

Code: [GNU Affero General Public License v3.0](LICENSE). Lexicon data: CC BY-SA 4.0 (see above).
Article extraction uses Mozilla's [Readability.js](LanguageApe/Resources/Readability/) (Apache License 2.0).
