import XCTest

/// Editing pages after import: fix OCR text, reorder and delete pages.
final class PageEditorUITests: UITestCase {
    private var editPagesButton: XCUIElement { app.buttons["Edit Pages"].firstMatch }

    /// Open the page editor from the reader toolbar (it may sit in the overflow menu on iPhone).
    private func openPageEditor(file: StaticString = #filePath, line: UInt = #line) {
        if !editPagesButton.waitForExistence(timeout: 3) {
            let more = app.navigationBars.buttons.matching(
                NSPredicate(format: "identifier == 'More' OR label == 'More'")).firstMatch
            if more.exists { more.tap() }
        }
        XCTAssertTrue(editPagesButton.waitForExistence(timeout: Self.timeout), "No Edit Pages button",
                      file: file, line: line)
        editPagesButton.tap()
        XCTAssertTrue(app.navigationBars["Edit Pages"].waitForExistence(timeout: Self.timeout),
                      "Page editor didn't open", file: file, line: line)
    }

    private func pageRow(_ number: Int) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Page \(number),")).firstMatch
    }

    func testEditPageTextUpdatesTheReader() {
        launchApp()
        openStory(Stories.twoPages)
        XCTAssertTrue(word("eerste").waitForExistence(timeout: Self.timeout))
        openPageEditor()

        let row = pageRow(1)
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        row.tap()
        let editor = app.textViews["pageTextEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: Self.timeout))
        editor.tap()
        selectAllAndDelete(in: editor)
        editor.typeText("Gecorrigeerde tekst hier.")
        app.buttons["Save"].tap()

        XCTAssertTrue(app.navigationBars["Edit Pages"].waitForExistence(timeout: Self.timeout))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(word("Gecorrigeerde").waitForExistence(timeout: Self.timeout), "Reader shows the old text")
        XCTAssertFalse(word("eerste").exists)
    }

    func testCancelKeepsOriginalText() {
        launchApp()
        openStory(Stories.twoPages)
        openPageEditor()
        pageRow(1).tap()
        let editor = app.textViews["pageTextEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: Self.timeout))
        editor.tap()
        editor.typeText(" Meer")
        app.buttons["Cancel"].tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(word("eerste").waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(word("Meer").exists)
    }

    #if os(iOS)
    func testDeletePageLeavesOnePage() {
        launchApp()
        openStory(Stories.twoPages)
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: Self.timeout))
        openPageEditor()

        pageRow(1).swipeLeft()
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: Self.timeout))
        delete.tap()
        XCTAssertTrue(waitForDisappearance(pageRow(2)))
        XCTAssertTrue(pageRow(1).exists)

        // The last page can't be deleted. (A swipe without actions can land as a tap and open the
        // text editor; back out of it if so.)
        pageRow(1).swipeLeft()
        XCTAssertFalse(app.buttons["Delete"].waitForExistence(timeout: 2))
        if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }

        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(word("tweede").waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["Page 1 of 2"].exists, "Single-page stories hide page navigation")
    }

    func testReorderPages() throws {
        #if !targetEnvironment(simulator)
        // On a physical iPhone, XCUITest's synthesized drag lifts the row but the list never takes
        // the move. Movement logic is covered by PageEditingTests.
        throw XCTSkip("Reorder drags can't be synthesized reliably on a physical device.")
        #endif
        launchApp()
        openStory(Stories.twoPages)
        openPageEditor()
        app.buttons["Edit"].tap()

        let handle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).element(boundBy: 1)
        XCTAssertTrue(handle.waitForExistence(timeout: Self.timeout), "No reorder handles")
        handle.press(forDuration: 0.5, thenDragTo: app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Reorder'")).element(boundBy: 0))
        // Two buttons read "Done": the EditButton (ends list editing) and the sheet's close button.
        // Depending on timing, list editing may already have ended after the drop.
        let endEditing = app.buttons.matching(NSPredicate(format: "label == 'Done' AND identifier != 'closePageEditor'"))
            .firstMatch
        if endEditing.exists { endEditing.tap() }
        let close = app.buttons["closePageEditor"]
        XCTAssertTrue(close.waitForExistence(timeout: Self.timeout), "Page editor should still be open")
        close.tap()

        XCTAssertTrue(word("tweede").waitForExistence(timeout: Self.timeout), "Page 2 should now come first")
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].exists)
    }
    #endif

    private func selectAllAndDelete(in editor: XCUIElement) {
        #if os(iOS)
        // Put the caret after the text (below the last line), then delete backwards.
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        if let current = editor.value as? String, !current.isEmpty {
            editor.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        }
        #else
        editor.typeKey("a", modifierFlags: .command)
        editor.typeKey(.delete, modifierFlags: [])
        #endif
    }
}
