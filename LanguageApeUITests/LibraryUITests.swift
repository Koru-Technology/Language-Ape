import XCTest

/// The library: seeded stories, switching study language, renaming and deleting.
final class LibraryUITests: UITestCase {
    func testLibraryShowsSpanishStoriesOnly() {
        launchApp()
        XCTAssertTrue(app.staticTexts[Stories.spanish].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts[Stories.twoPages].exists)
        XCTAssertFalse(app.staticTexts[Stories.dutch].exists)
        XCTAssertFalse(app.staticTexts[Stories.japanese].exists)
    }

    func testSwitchingLanguageShowsThatLanguagesStories() {
        launchApp()
        XCTAssertTrue(app.staticTexts[Stories.spanish].waitForExistence(timeout: Self.timeout))
        chooseLanguage("Dutch")
        XCTAssertTrue(app.staticTexts[Stories.dutch].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts[Stories.spanish].exists)
        XCTAssertTrue(element(labelContaining: "Study language: Dutch", in: app.buttons)
            .waitForExistence(timeout: Self.timeout))
    }

    func testEmptyLibraryShowsEmptyState() {
        launchApp(seed: false)
        XCTAssertTrue(app.staticTexts["No Spanish Stories"].waitForExistence(timeout: Self.timeout))
    }

    func testRenameStory() {
        launchApp()
        let row = app.staticTexts[Stories.spanish]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        showContextMenu(on: row)
        let rename = app.buttons["Rename…"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: Self.timeout))
        rename.tap()

        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: Self.timeout))
        clearAndType(field, "Mercado nuevo")
        renameButton.tap()

        XCTAssertTrue(app.staticTexts["Mercado nuevo"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts[Stories.spanish].exists)
    }

    func testDeleteStoryFromContextMenu() {
        launchApp()
        let row = app.staticTexts[Stories.twoPages]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        showContextMenu(on: row)
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: Self.timeout))
        delete.tap()
        XCTAssertTrue(waitForDisappearance(app.staticTexts[Stories.twoPages]))
        XCTAssertTrue(app.staticTexts[Stories.spanish].exists)
    }

    #if os(iOS)
    func testDeleteStoryBySwiping() {
        launchApp()
        let row = app.staticTexts[Stories.twoPages]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        row.swipeLeft()
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: Self.timeout))
        delete.tap()
        XCTAssertTrue(waitForDisappearance(app.staticTexts[Stories.twoPages]))
    }
    #endif

    // MARK: - Helpers

    private var renameButton: XCUIElement {
        // The alert's confirm button (not the "Rename" swipe action).
        app.alerts.buttons["Rename"].exists ? app.alerts.buttons["Rename"] : app.buttons["Rename"].firstMatch
    }

    private func clearAndType(_ field: XCUIElement, _ text: String) {
        field.tap()
        #if os(iOS)
        if let current = field.value as? String, !current.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        }
        #else
        field.typeKey("a", modifierFlags: .command)
        field.typeKey(.delete, modifierFlags: [])
        #endif
        field.typeText(text)
    }
}

extension UITestCase {
    /// Pick a study language from the toolbar menu.
    func chooseLanguage(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(languagePicker.waitForExistence(timeout: Self.timeout), "Language menu not found",
                      file: file, line: line)
        languagePicker.tap()
        let item = element(labelContaining: name, in: app.buttons)
        XCTAssertTrue(item.waitForExistence(timeout: Self.timeout), "\(name) not in language menu",
                      file: file, line: line)
        item.tap()
    }
}
