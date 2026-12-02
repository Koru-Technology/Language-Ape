import XCTest

/// Reading position, Continue Reading, and the reader's VoiceOver paragraph elements.
final class ReaderPositionUITests: UITestCase {
    func testContinueReadingReopensOnTheLastPage() {
        launchApp()
        XCTAssertFalse(app.staticTexts["Continue Reading"].exists, "Nothing has been opened yet")
        openStory(Stories.twoPages)
        app.buttons["Next Page"].tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: Self.timeout))

        openSidebarItem("Library")
        let continueRow = app.buttons["continueReading"].firstMatch
        XCTAssertTrue(continueRow.waitForExistence(timeout: Self.timeout), "No Continue Reading row")
        XCTAssertTrue(element(labelContaining: "Page 2 of 2", in: app.descendants(matching: .any)).exists)

        continueRow.tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(word("segunda").waitForExistence(timeout: Self.timeout))
    }

    func testScrollPositionIsRestoredByParagraph() {
        // Very large text so each of the sample's two paragraphs is taller than the screen.
        launchApp(arguments: ["-readerFontSize", "60"])
        openStory(Stories.spanish)
        XCTAssertTrue(word("Cada").waitForExistence(timeout: Self.timeout))
        let scrollView = app.scrollViews.firstMatch
        for _ in 0..<6 { scrollView.swipeUp() }
        XCTAssertFalse(word("Cada").isHittable, "The first paragraph should have scrolled away")

        openSidebarItem("Library")
        openStory(Stories.spanish)
        let secondParagraph = word("Después")
        XCTAssertTrue(secondParagraph.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(secondParagraph.isHittable, "The reader should reopen at the second paragraph")
        XCTAssertFalse(word("Cada").isHittable, "The reader shouldn't reopen at the top")
    }

    #if os(iOS)
    /// With VoiceOver (forced here by a setting), a paragraph is one element that reads as text,
    /// and its value reports the selected word and translation. XCUITest can't send iOS adjustable
    /// actions (stepping is covered by `ReaderAccessibilityTests`), and it still lists the words
    /// inside an element whose children VoiceOver ignores, so only the paragraph is checked here.
    func testParagraphIsOneElementWithSelectionValue() {
        launchApp(arguments: ["-readerParagraphAccessibility", "YES"])
        openStory(Stories.spanish)
        let paragraph = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Cada sábado por la mañana'")).firstMatch
        XCTAssertTrue(paragraph.waitForExistence(timeout: Self.timeout), "No paragraph element")

        // Tapping still selects words: the first word sits at the paragraph's top-left corner.
        paragraph.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 12, dy: 12)).tap()
        assertTranslation("EN(Cada)")
        XCTAssertEqual(paragraph.value as? String, "Cada: EN(Cada)")
    }
    #endif
}
