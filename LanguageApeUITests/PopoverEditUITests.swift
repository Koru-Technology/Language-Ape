import XCTest

/// Edit Line (reader's … menu): fix the selected text on the page, then Done or Enter.
final class PopoverEditUITests: UITestCase {
    private var editField: XCUIElement { app.textFields["editField"].firstMatch }

    private func startEditing(_ word: String) {
        launchApp()
        openStory(Stories.market)
        tapWord(word)
        assertTranslation("EN(\(word))")
        chooseReaderOption("Edit Line")
        XCTAssertTrue(editField.waitForExistence(timeout: Self.timeout), "No edit field")
        XCTAssertEqual(editField.value as? String, word, "The field starts with the selected text")
    }

    private func replaceText(with text: String) {
        editField.tap()
        if let current = editField.value as? String, !current.isEmpty {
            editField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        }
        editField.typeText(text)
    }

    @MainActor
    func testDoneReplacesTheWordOnThePage() {
        startEditing("zaterdagochtend")
        replaceText(with: "zondagochtend")
        app.buttons["editDone"].firstMatch.tap()
        XCTAssertTrue(word("zondagochtend").waitForExistence(timeout: Self.timeout), "The page wasn't updated")
        XCTAssertFalse(word("zaterdagochtend").exists)
        XCTAssertFalse(editField.exists)
        XCTAssertFalse(popover.exists, "No popover after editing")
    }

    @MainActor
    func testEnterConfirmsTheEdit() {
        startEditing("zaterdagochtend")
        replaceText(with: "zondagochtend\n")
        XCTAssertTrue(word("zondagochtend").waitForExistence(timeout: Self.timeout), "The page wasn't updated")
    }

    @MainActor
    func testCancelKeepsTheOriginal() {
        startEditing("zaterdagochtend")
        replaceText(with: "iets")
        app.buttons["editCancel"].firstMatch.tap()
        XCTAssertFalse(editField.exists)
        assertTranslation("EN(zaterdagochtend)")
        XCTAssertTrue(word("zaterdagochtend").exists)
        XCTAssertFalse(word("iets").exists)
    }

    @MainActor
    func testEditLineIsDisabledWithoutASelection() {
        launchApp()
        openStory(Stories.market)
        openReaderOptions()
        let item = app.buttons["Edit Line"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: Self.timeout), "No Edit Line in the … menu")
        XCTAssertFalse(item.isEnabled, "Edit Line needs a selection")
        dismissMenu()
    }

    @MainActor
    func testPopoverHasNoPencil() {
        launchApp()
        openStory(Stories.market)
        tapWord("markt")
        assertTranslation("EN(markt)")
        XCTAssertFalse(app.buttons["editButton"].exists)
        XCTAssertFalse(app.buttons["Edit Word"].exists)
    }
}
