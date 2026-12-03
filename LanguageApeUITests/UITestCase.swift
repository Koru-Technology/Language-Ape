import XCTest

/// Base class for Language Ape UI tests. Each test launches a fresh app in UI-testing mode
/// (`-ui-testing`, see `UITestingConfiguration` in the app): in-memory seeded data, a fake
/// translator that answers "EN(<text>)", and pack statuses chosen per test.
@MainActor
class UITestCase: XCTestCase {
    enum Packs: String { case installed, downloadable, unsupported }
    enum Translation: String { case ok, notInstalled, error }

    /// Seeded story titles (see `SampleStories` and `UITestingConfiguration`), newest first.
    enum Stories {
        /// "Elke zaterdagochtend gaat Sanne met haar oma naar de markt. …"
        static let market = "Op de markt"
        static let seaside = "Een dag aan zee"
        /// Page 1 "Dit is de eerste pagina." (with a placeholder photo), page 2 "Dit is de tweede pagina."
        static let twoPages = "Twee pagina's"
    }

    static let timeout: TimeInterval = 10

    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        app?.terminate()
        app = nil
    }

    /// Launch the app in UI-testing mode. `arguments` are extra launch arguments, e.g.
    /// `["-readerFontSize", "40"]` to override a setting.
    @discardableResult
    func launchApp(packs: Packs = .installed,
                   translation: Translation = .ok, seed: Bool = true,
                   onboarding: Bool = false,
                   revealHidden: Bool = false,
                   studyWords: Bool = false,
                   arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"] + arguments
        app.launchEnvironment = [
            "UITEST_PACKS": packs.rawValue,
            "UITEST_TRANSLATION": translation.rawValue,
            "UITEST_SEED": seed ? "samples" : "empty",
            "UITEST_ONBOARDING": onboarding ? "show" : "skip",
            "UITEST_REVEAL": revealHidden ? "hidden" : "immediate",
            "UITEST_WORDS": studyWords ? "progress" : "none",
        ]
        app.launch()
        self.app = app
        return app
    }

    // MARK: - Elements

    /// A word token in the reader. Tokens are exposed as buttons labelled with the word.
    func word(_ text: String) -> XCUIElement { app.buttons[text].firstMatch }

    var popover: XCUIElement { app.otherElements["translationPopover"] }
    var translationText: XCUIElement { app.staticTexts["translationText"] }
    var saveButton: XCUIElement { app.buttons["Add to Study List"].firstMatch }
    var unsaveButton: XCUIElement { app.buttons["Remove from Study List"].firstMatch }
    /// The book button that reveals a hidden translation (`UITEST_REVEAL=hidden`).
    var revealButton: XCUIElement { app.buttons["revealButton"].firstMatch }

    func element(labelContaining text: String, in query: XCUIElementQuery) -> XCUIElement {
        query.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    // MARK: - Navigation

    /// Go to "Library" or "Study List". On iPhone the split view is collapsed, so this pops back
    /// to the sidebar first; on Mac and iPad the sidebar is always visible.
    func openSidebarItem(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let item = app.staticTexts[title].firstMatch
        #if os(iOS)
        var attempts = 0
        while !isSidebarVisible, attempts < 4 {
            let back = app.navigationBars.buttons["BackButton"].firstMatch
            guard back.exists else { break }
            back.tap()
            attempts += 1
        }
        #endif
        XCTAssertTrue(item.waitForExistence(timeout: Self.timeout), "Sidebar item \(title) not found",
                      file: file, line: line)
        item.tap()
    }

    #if os(iOS)
    private var isSidebarVisible: Bool {
        app.navigationBars["Language Ape"].exists && app.staticTexts["Study List"].exists
    }
    #endif

    /// Open a story from the library by its title.
    func openStory(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.staticTexts[title].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "Story \(title) not in library",
                      file: file, line: line)
        row.tap()
    }

    /// Tap a word in the reader and wait for its translation popover.
    func tapWord(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let token = word(text)
        XCTAssertTrue(token.waitForExistence(timeout: Self.timeout), "Word \(text) not found",
                      file: file, line: line)
        token.tap()
        XCTAssertTrue(popover.waitForExistence(timeout: Self.timeout), "No popover after tapping \(text)",
                      file: file, line: line)
    }

    func assertTranslation(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label == %@", expected)
        let matched = expectation(for: predicate, evaluatedWith: translationText)
        let result = XCTWaiter.wait(for: [matched], timeout: Self.timeout)
        XCTAssertEqual(result, .completed,
                       "Expected translation \(expected), got \(translationText.exists ? translationText.label : "none")",
                       file: file, line: line)
    }

    /// Tap a toolbar button that iPhone may have moved into the navigation bar's overflow ("More") menu.
    func tapToolbarButton(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[label].firstMatch
        if !button.waitForExistence(timeout: 3) {
            let more = app.navigationBars.buttons.matching(
                NSPredicate(format: "identifier == 'More' OR label == 'More'")).firstMatch
            if more.exists { more.tap() }
        }
        XCTAssertTrue(button.waitForExistence(timeout: Self.timeout), "No \(label) button", file: file, line: line)
        button.tap()
    }

    /// Show the context menu for an element (long press on iOS, right-click on Mac).
    func showContextMenu(on element: XCUIElement) {
        #if os(iOS)
        element.press(forDuration: 1.2)
        #else
        element.rightClick()
        #endif
    }

    /// Wait until `element` no longer exists.
    func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval = UITestCase.timeout) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter.wait(for: [gone], timeout: timeout) == .completed
    }
}
