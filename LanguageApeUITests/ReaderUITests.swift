import XCTest

/// Reading: tap and drag to translate, saving words, page navigation.
final class ReaderUITests: UITestCase {
    func testTapWordShowsTranslation() {
        launchApp()
        openStory(Stories.spanish)
        tapWord("mercado")
        assertTranslation("EN(mercado)")
        XCTAssertTrue(word("mercado").isSelected)
    }

    func testTappingAnotherWordReplacesTranslation() {
        launchApp()
        openStory(Stories.spanish)
        tapWord("mercado")
        assertTranslation("EN(mercado)")
        tapWord("abuela")
        assertTranslation("EN(abuela)")
    }

    func testSaveWordHighlightsItAndListsItInSavedWords() {
        launchApp()
        openStory(Stories.spanish)
        tapWord("mercado")
        assertTranslation("EN(mercado)")
        XCTAssertTrue(saveButton.waitForExistence(timeout: Self.timeout))
        saveButton.tap()
        XCTAssertTrue(unsaveButton.waitForExistence(timeout: Self.timeout))
        XCTAssertEqual(word("mercado").value as? String, "Saved")

        openSidebarItem("Saved Words")
        XCTAssertTrue(app.staticTexts["mercado"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["EN(mercado)"].exists)

        // The highlight is still there when the story is reopened.
        openSidebarItem("Library")
        openStory(Stories.spanish)
        XCTAssertTrue(word("mercado").waitForExistence(timeout: Self.timeout))
        XCTAssertEqual(word("mercado").value as? String, "Saved")
        XCTAssertNotEqual(word("abuela").value as? String, "Saved")
    }

    func testUnsaveRemovesHighlight() {
        launchApp()
        openStory(Stories.spanish)
        tapWord("abuela")
        assertTranslation("EN(abuela)")
        saveButton.tap()
        XCTAssertTrue(unsaveButton.waitForExistence(timeout: Self.timeout))
        unsaveButton.tap()
        XCTAssertTrue(saveButton.waitForExistence(timeout: Self.timeout))
        XCTAssertNotEqual(word("abuela").value as? String, "Saved")
    }

    #if os(iOS)
    func testLongPressDragSelectsPhrase() {
        launchApp()
        openStory(Stories.spanish)
        let start = word("mercado"), end = word("abuela")
        XCTAssertTrue(start.waitForExistence(timeout: Self.timeout))
        start.press(forDuration: 0.6, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(popover.waitForExistence(timeout: Self.timeout))
        assertTranslation("EN(mercado con su abuela)")
        for token in ["mercado", "con", "su", "abuela"] {
            XCTAssertTrue(word(token).isSelected, "\(token) should be selected")
        }
        XCTAssertFalse(word("Compran").isSelected)
    }

    /// Regression: a drag gesture once stopped the reader's ScrollView from scrolling on iOS.
    func testSwipeScrollsTheReaderWithoutSelecting() {
        // Large text so the sample page overflows the screen.
        launchApp(arguments: ["-readerFontSize", "40"])
        openStory(Stories.spanish)
        let first = word("Cada")
        XCTAssertTrue(first.waitForExistence(timeout: Self.timeout))
        let before = first.frame.minY
        app.scrollViews.firstMatch.swipeUp()
        XCTAssertLessThan(first.frame.minY, before - 50, "The page should scroll up")
        XCTAssertFalse(popover.exists, "A swipe must scroll, not select")
    }
    #endif

    func testTapOnBlankSpaceBesideTextClosesPopover() {
        launchApp()
        openStory(Stories.spanish)
        tapWord("mercado")
        // "naranja" ends the first paragraph alone on its line; the space to its right is blank.
        let lastWordOnLine = word("naranja")
        XCTAssertTrue(lastWordOnLine.exists)
        lastWordOnLine.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 200, dy: 0))
            .tap()
        XCTAssertTrue(waitForDisappearance(popover), "Tapping blank space should close the popover")
        XCTAssertFalse(word("mercado").isSelected)
    }

    func testTapBelowTheTextClosesPopover() {
        launchApp()
        openStory(Stories.spanish)
        tapWord("mercado")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        XCTAssertTrue(waitForDisappearance(popover, timeout: 3))
    }

    func testPageNavigation() {
        launchApp()
        openStory(Stories.twoPages)
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(word("primera").exists)
        let previous = app.buttons["Previous Page"], next = app.buttons["Next Page"]
        XCTAssertFalse(previous.isEnabled)

        next.tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(word("segunda").waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(next.isEnabled)

        previous.tap()
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(word("primera").waitForExistence(timeout: Self.timeout))
    }

    func testChangingPageClosesPopover() {
        launchApp()
        openStory(Stories.twoPages)
        tapWord("primera")
        app.buttons["Next Page"].tap()
        XCTAssertTrue(waitForDisappearance(popover))
    }

    func testJapaneseWordTapShowsTranslation() {
        launchApp(language: "ja")
        openStory(Stories.japanese)
        // Japanese has no spaces; the tokenizer splits words. "公園" is the first word on the page.
        let token = word("公園")
        XCTAssertTrue(token.waitForExistence(timeout: Self.timeout), "Japanese tokens not found")
        token.tap()
        XCTAssertTrue(popover.waitForExistence(timeout: Self.timeout))
        assertTranslation("EN(公園)")
    }
}
