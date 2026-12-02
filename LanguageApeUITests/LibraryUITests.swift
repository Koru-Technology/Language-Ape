import XCTest

/// The library: seeded stories, renaming and deleting.
final class LibraryUITests: UITestCase {
    func testLibraryShowsSeededStories() {
        launchApp()
        XCTAssertTrue(app.staticTexts[Stories.market].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts[Stories.seaside].exists)
        XCTAssertTrue(app.staticTexts[Stories.twoPages].exists)
    }

    func testEmptyLibraryShowsEmptyState() {
        launchApp(seed: false)
        XCTAssertTrue(app.staticTexts["No Stories Yet"].waitForExistence(timeout: Self.timeout))
    }

    func testRenameStory() {
        launchApp()
        let row = app.staticTexts[Stories.market]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        showContextMenu(on: row)
        let rename = app.buttons["Rename…"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: Self.timeout))
        rename.tap()

        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: Self.timeout))
        clearAndType(field, "Nieuwe markt")
        renameButton.tap()

        XCTAssertTrue(app.staticTexts["Nieuwe markt"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts[Stories.market].exists)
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
        XCTAssertTrue(app.staticTexts[Stories.market].exists)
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
