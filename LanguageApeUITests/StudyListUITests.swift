import XCTest

/// The Study List (formerly Saved Words): its name, and the context link back to where a word was saved.
final class StudyListUITests: UITestCase {
    @MainActor
    func testSidebarShowsStudyList() {
        launchApp()
        openSidebarItem("Study List")
        XCTAssertTrue(app.staticTexts["Your Study List Is Empty"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["Saved Words"].exists)
    }

    @MainActor
    func testContextOpensTheStoryWhereTheWordWasSaved() {
        launchApp()
        openStory(Stories.twoPages)
        app.buttons["Next Page"].tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: Self.timeout))
        tapWord("tweede")
        assertTranslation("EN(tweede)")
        XCTAssertTrue(saveButton.waitForExistence(timeout: Self.timeout))
        saveButton.tap()
        XCTAssertTrue(unsaveButton.waitForExistence(timeout: Self.timeout))

        // Leave the reader on page 1, so opening on page 2 can only come from the saved location.
        app.buttons["Previous Page"].tap()
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: Self.timeout))

        openSidebarItem("Study List")
        let row = app.staticTexts["tweede"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        row.tap()
        let context = app.buttons["contextLink"].firstMatch
        XCTAssertTrue(context.waitForExistence(timeout: Self.timeout), "Context isn't a link")
        context.tap()

        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: Self.timeout),
                      "The reader should open on the page where the word was saved")
        XCTAssertTrue(word("tweede").waitForExistence(timeout: Self.timeout))
    }
}
