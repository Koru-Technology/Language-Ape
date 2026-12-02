# Language Ape

Learn a language by reading real text. Photograph a page in the language you're learning, and Language Ape turns it into a story you can read. Tap a word, or drag across a phrase, to see its translation, then save it to your word list.

Everything runs on your device with Apple's frameworks: Vision for text recognition, Translation for translation, and NaturalLanguage for splitting text into words. There's no account and no server, and your text never leaves the device.

**Platforms:** iOS 26+ and macOS 26+ (one SwiftUI multiplatform target)
**Languages (v1):** Spanish, Dutch and Japanese. A language becomes available once its Apple translation pack is installed, and the app offers to download it.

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

## Project layout

```
LanguageApe/
  Models/      SwiftData models: Story, StoryPage, SavedWord, plus StudyLanguage
  Services/    OCR, tokenizing, translation, language-pack availability
  Views/       Library, Capture, Reader, Vocabulary, Languages
  Support/     Cross-platform helpers
LanguageApeTests/              Fast unit tests (Swift Testing)
LanguageApeIntegrationTests/   Real OCR, import pipeline, real translation
LanguageApeUITests/            XCUITest flows against a seeded in-memory app
scripts/test                   Test runner used locally and in CI
```

See [CONVENTIONS.md](CONVENTIONS.md) for the architecture rules contributors follow.

## License

[GNU Affero General Public License v3.0](LICENSE)
