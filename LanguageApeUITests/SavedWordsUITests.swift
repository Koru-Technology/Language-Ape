import XCTest

/// The Study List: search, delete, and opening the story a word came from.
final class SavedWordsUITests: UITestCase {
    func testEmptyStateBeforeSavingAnything() {
        launchApp()
        openSidebarItem("Study List")
        XCTAssertTrue(app.staticTexts["Your Study List Is Empty"].waitForExistence(timeout: Self.timeout))
    }

    func testSearchFiltersWordsAndTranslations() {
        launchApp()
        saveWords(["markt", "koffie"], from: Stories.market)
        openSidebarItem("Study List")
        XCTAssertTrue(app.staticTexts["markt"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["koffie"].exists)

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: Self.timeout))
        search.tap()
        search.typeText("koff")
        XCTAssertTrue(waitForDisappearance(app.staticTexts["markt"]))
        XCTAssertTrue(app.staticTexts["koffie"].exists)
    }

    func testDeleteSavedWord() {
        launchApp()
        saveWords(["markt", "koffie"], from: Stories.market)
        openSidebarItem("Study List")
        let row = app.staticTexts["markt"]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        showContextMenu(on: row)
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: Self.timeout))
        delete.tap()
        XCTAssertTrue(waitForDisappearance(row))
        XCTAssertTrue(app.staticTexts["koffie"].exists)
    }

    func testOpenStoryFromSavedWord() {
        launchApp()
        saveWords(["markt"], from: Stories.market)
        openSidebarItem("Study List")
        let row = app.staticTexts["markt"]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        row.tap()

        let openStory = app.buttons["Open Story"]
        XCTAssertTrue(openStory.waitForExistence(timeout: Self.timeout))
        openStory.tap()

        XCTAssertTrue(word("markt").waitForExistence(timeout: Self.timeout), "Reader didn't open")
        XCTAssertEqual(word("markt").value as? String, "Saved")
    }

    // MARK: - Helpers

    /// Open `story`, save each word with the popover's star, then leave the reader.
    private func saveWords(_ words: [String], from story: String) {
        openStory(story)
        for text in words {
            tapWord(text)
            assertTranslation("EN(\(text))")
            XCTAssertTrue(saveButton.waitForExistence(timeout: Self.timeout))
            saveButton.tap()
            XCTAssertTrue(unsaveButton.waitForExistence(timeout: Self.timeout))
        }
    }
}
