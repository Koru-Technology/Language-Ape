import XCTest

/// The popover's pencil: edit the selected word or phrase in place, then Done or Enter.
final class PopoverEditUITests: UITestCase {
    private var editButton: XCUIElement { app.buttons["editButton"].firstMatch }
    private var editField: XCUIElement { app.textFields["editField"].firstMatch }

    private func startEditing(_ word: String) {
        launchApp()
        openStory(Stories.market)
        tapWord(word)
        XCTAssertTrue(editButton.waitForExistence(timeout: Self.timeout), "No pencil in the popover")
        editButton.tap()
        XCTAssertTrue(editField.waitForExistence(timeout: Self.timeout), "No edit field")
    }

    private func replaceText(with text: String) {
        editField.tap()
        if let current = editField.value as? String, !current.isEmpty {
            editField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        }
        editField.typeText(text)
    }

    @MainActor
    func testDoneTranslatesTheEditedWord() {
        startEditing("markt")
        replaceText(with: "markten")
        app.buttons["editDone"].firstMatch.tap()
        assertTranslation("EN(markten)")
        XCTAssertFalse(editField.exists)
    }

    @MainActor
    func testEnterConfirmsTheEdit() {
        startEditing("markt")
        replaceText(with: "de markt\n")
        assertTranslation("EN(de markt)")
    }

    @MainActor
    func testCancelKeepsTheOriginal() {
        startEditing("markt")
        replaceText(with: "iets anders")
        app.buttons["editCancel"].firstMatch.tap()
        XCTAssertFalse(editField.exists)
        assertTranslation("EN(markt)")
    }

    @MainActor
    func testStarSavesTheEditedWord() {
        startEditing("markt")
        replaceText(with: "markten")
        app.buttons["editDone"].firstMatch.tap()
        assertTranslation("EN(markten)")
        saveButton.tap()
        XCTAssertTrue(unsaveButton.waitForExistence(timeout: Self.timeout))
        openSidebarItem("Study List")
        XCTAssertTrue(app.staticTexts["markten"].waitForExistence(timeout: Self.timeout))
    }
}
