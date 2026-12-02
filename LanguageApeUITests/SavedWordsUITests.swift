import XCTest

/// The Saved Words list: search, delete, and opening the story a word came from.
final class SavedWordsUITests: UITestCase {
    func testEmptyStateBeforeSavingAnything() {
        launchApp()
        openSidebarItem("Saved Words")
        XCTAssertTrue(app.staticTexts["No Saved Words"].waitForExistence(timeout: Self.timeout))
    }

    func testSearchFiltersWordsAndTranslations() {
        launchApp()
        saveWords(["mercado", "abuela"], from: Stories.spanish)
        openSidebarItem("Saved Words")
        XCTAssertTrue(app.staticTexts["mercado"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["abuela"].exists)

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: Self.timeout))
        search.tap()
        search.typeText("abue")
        XCTAssertTrue(waitForDisappearance(app.staticTexts["mercado"]))
        XCTAssertTrue(app.staticTexts["abuela"].exists)
    }

    func testDeleteSavedWord() {
        launchApp()
        saveWords(["mercado", "abuela"], from: Stories.spanish)
        openSidebarItem("Saved Words")
        let row = app.staticTexts["mercado"]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        showContextMenu(on: row)
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: Self.timeout))
        delete.tap()
        XCTAssertTrue(waitForDisappearance(row))
        XCTAssertTrue(app.staticTexts["abuela"].exists)
    }

    func testOpenStoryFromSavedWord() {
        launchApp()
        saveWords(["mercado"], from: Stories.spanish)
        openSidebarItem("Saved Words")
        let row = app.staticTexts["mercado"]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        row.tap()

        let openStory = app.buttons["Open Story"]
        XCTAssertTrue(openStory.waitForExistence(timeout: Self.timeout))
        openStory.tap()

        XCTAssertTrue(word("mercado").waitForExistence(timeout: Self.timeout), "Reader didn't open")
        XCTAssertEqual(word("mercado").value as? String, "Saved")
    }

    func testSavedWordsArePerLanguage() {
        launchApp()
        saveWords(["mercado"], from: Stories.spanish)
        openSidebarItem("Saved Words")
        XCTAssertTrue(app.staticTexts["mercado"].waitForExistence(timeout: Self.timeout))
        chooseLanguage("Dutch")
        XCTAssertTrue(app.staticTexts["No Saved Words"].waitForExistence(timeout: Self.timeout))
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
