import XCTest

/// Editing a saved word: correct the translation, add a note, find it by the note.
final class SavedWordEditingUITests: UITestCase {
    func testEditTranslationAndNoteShowsInList() {
        launchApp()
        openStory(Stories.spanish)
        tapWord("mercado")
        assertTranslation("EN(mercado)")
        XCTAssertTrue(saveButton.waitForExistence(timeout: Self.timeout))
        saveButton.tap()
        XCTAssertTrue(unsaveButton.waitForExistence(timeout: Self.timeout))

        openSidebarItem("Saved Words")
        let row = app.staticTexts["mercado"]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        row.tap()

        // The detail shows the source sentence and lets the translation and note be edited.
        let translation = field("savedWordTranslation")
        XCTAssertTrue(translation.waitForExistence(timeout: Self.timeout))
        replaceText(in: translation, with: "market (outdoor)")
        let note = field("savedWordNote")
        XCTAssertTrue(note.exists)
        note.tap()
        note.typeText("Saturday shopping")
        XCTAssertTrue(element(labelContaining: "Cada sábado", in: app.staticTexts).exists,
                      "Context sentence should be shown")
        app.buttons["Done"].firstMatch.tap()

        XCTAssertTrue(app.staticTexts["market (outdoor)"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["EN(mercado)"].exists)
        XCTAssertTrue(element(labelContaining: "Saturday shopping", in: app.staticTexts).exists)

        // Search matches notes.
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: Self.timeout))
        search.tap()
        search.typeText("saturday")
        XCTAssertTrue(app.staticTexts["mercado"].waitForExistence(timeout: Self.timeout))
    }

    // MARK: - Helpers

    /// Vertical-axis text fields appear as text views on iOS, so match any element type.
    private func field(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func replaceText(in field: XCUIElement, with text: String) {
        // Tap past the end of the text so the cursor lands after it, then delete it all.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        let current = (field.value as? String) ?? ""
        #if os(iOS)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 4))
        #else
        field.typeKey("a", modifierFlags: .command)
        field.typeKey(.delete, modifierFlags: [])
        #endif
        field.typeText(text)
    }
}
