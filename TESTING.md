# Testing Language Ape

There are three layers of tests. Run the fast one constantly and the others before pushing.

| Layer | Target | Runs on | What it covers | Time |
|---|---|---|---|---|
| Unit | `LanguageApeTests` | macOS, Simulator, iPhone | Pure logic: models, `AppState`, `ReaderModel`, selection, tokenizing, page cleanup, import rules | seconds |
| Integration | `LanguageApeIntegrationTests` | macOS, Simulator, iPhone | Real Vision OCR on rendered pages, photo → cleanup → saved story → reader, real on-device translation | ~15 s |
| UI | `LanguageApeUITests` | Simulator, iPhone | Tapping, dragging, saving and navigating in the real app, with seeded data and a fake translator | a few minutes |

## Running

```sh
scripts/test                  # unit tests on macOS
scripts/test integration      # integration tests on macOS
scripts/test ui               # UI tests on the iOS Simulator
scripts/test ios              # all three layers on the iOS Simulator
scripts/test device           # all three layers on a connected iPhone
scripts/test all              # unit + integration on macOS, then everything on the Simulator

scripts/test --only LanguageApeTests/ReaderModelTests     # one suite (any mode)
scripts/test ui --only LanguageApeUITests/ReaderUITests/testTapWordShowsTranslation
```

The script regenerates the Xcode project when `project.yml` or a source folder changed, and keeps
logs and `.xcresult` bundles in `build/test-results/`. Open an `.xcresult` in Xcode to see failures,
screenshots and coverage. In Xcode itself, ⌘U runs all three targets.

**Device runs** need the iPhone unlocked and the Personal Team developer profile trusted
(Settings › General › VPN & Device Management). Keep the phone unlocked while UI tests run.

**Real translation tests** skip themselves, rather than fail, in the Simulator (the Translation
framework doesn't work there) and for any language whose pack isn't installed into English. To run
them on a Mac, install Spanish, Dutch and Japanese in System Settings › General › Language & Region ›
Translation Languages. The skips are listed in the output ("was cancelled").

## CI

`.github/workflows/tests.yml` runs unit and integration tests on macOS, then everything on an iOS
Simulator, for every push to `main` and every pull request. CI has no signing team, so it sets
`ADHOC_SIGNING=1`. Failed runs upload `build/test-results/`.

## How the app is made testable

- **`Translator` protocol.** Views get a translator from `appState.makeTranslator(for:)`.
  `FakeTranslator` returns `EN(<text>)`, can fail with `.notInstalled` or `.other`, and can be given a
  delay to test loading and stale results.
- **Injected `AppState`.** `AppState(defaults:nativeLanguage:statusProvider:translatorFactory:)`.
  Tests pass a throwaway `UserDefaults(suiteName:)` and a fixed pack status.
- **In-memory SwiftData.** `ModelContainer.languageApe(inMemory: true)`. When the app is only hosting
  unit tests it uses an in-memory store too, so running tests on your iPhone never touches your library.
- **Logic outside views.** `ReaderModel` (reader behavior), `SelectionModel`, `ReaderPage`,
  `PageImport` and `PageCleaner` are plain types. Unit tests drive `ReaderModel` with synthetic word
  frames instead of real gestures.
- **UI-testing launch mode** (Debug builds only, `Support/UITestingConfiguration.swift`). Launch with
  `-ui-testing` and these environment variables:

  | Variable | Values | Default |
  |---|---|---|
  | `UITEST_LANGUAGE` | `es`, `nl`, `ja`, `none` (first-launch picker) | `es` |
  | `UITEST_PACKS` | `installed`, `downloadable`, `unsupported` | `installed` |
  | `UITEST_TRANSLATION` | `ok`, `notInstalled`, `error` | `ok` |
  | `UITEST_SEED` | `samples` (a sample story per language plus a two-page Spanish story whose first page has a placeholder photo), `empty` | `samples` |
  | `UITEST_ONBOARDING` | `skip` (tips already seen), `show` (first-run tips appear) | `skip` |

  Data is in memory, settings go to a throwaway defaults suite, and animations are off on iOS.
- **Accessibility hooks.** The popover is `translationPopover`, the translated text is
  `translationText`, words are buttons with the value "Saved" when highlighted and the selected trait
  when selected. These double as VoiceOver improvements, so prefer them over test-only identifiers.

## Adding tests

- **New logic** goes in a plain type with unit tests (Swift Testing: `import Testing`,
  `@testable import LanguageApe`, `#expect`). Suites run on the main actor by default.
- **A bug fix** starts with a test that fails without the fix.
- **Anything that calls Vision or Translation**, or crosses several services, gets an integration test.
  `PageRenderer` draws synthetic pages (heading, body, page number) and `OCRMatch.recall` compares OCR
  output with the source. Assert on word overlap, not exact strings, because OCR output varies slightly.
- **A user-visible flow** gets a UI test. Launch with the helpers in `LanguageApeUITests`, find
  elements by accessibility label or identifier, and use `waitForExistence(timeout:)` instead of sleeps.
  XCTest classes need `@MainActor` (the UI test target isn't MainActor by default).
- **Static constants** used in `@Test(arguments:)` must be `nonisolated static let`, because of the
  project's MainActor default isolation.
