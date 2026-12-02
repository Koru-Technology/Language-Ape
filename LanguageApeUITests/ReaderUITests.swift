import XCTest

/// Reading: tap and drag to translate, saving words, page navigation.
final class ReaderUITests: UITestCase {
    func testTapWordShowsTranslation() {
        launchApp()
        openStory(Stories.market)
        tapWord("markt")
        assertTranslation("EN(markt)")
        XCTAssertTrue(word("markt").isSelected)
    }

    func testTappingAnotherWordReplacesTranslation() {
        launchApp()
        openStory(Stories.market)
        tapWord("markt")
        assertTranslation("EN(markt)")
        tapWord("koffie")
        assertTranslation("EN(koffie)")
    }

    func testSaveWordHighlightsItAndListsItInSavedWords() {
        launchApp()
        openStory(Stories.market)
        tapWord("markt")
        assertTranslation("EN(markt)")
        XCTAssertTrue(saveButton.waitForExistence(timeout: Self.timeout))
        saveButton.tap()
        XCTAssertTrue(unsaveButton.waitForExistence(timeout: Self.timeout))
        XCTAssertEqual(word("markt").value as? String, "Saved")

        openSidebarItem("Saved Words")
        XCTAssertTrue(app.staticTexts["markt"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["EN(markt)"].exists)

        // The highlight is still there when the story is reopened.
        openSidebarItem("Library")
        openStory(Stories.market)
        XCTAssertTrue(word("markt").waitForExistence(timeout: Self.timeout))
        XCTAssertEqual(word("markt").value as? String, "Saved")
        XCTAssertNotEqual(word("koffie").value as? String, "Saved")
    }

    func testUnsaveRemovesHighlight() {
        launchApp()
        openStory(Stories.market)
        tapWord("koffie")
        assertTranslation("EN(koffie)")
        saveButton.tap()
        XCTAssertTrue(unsaveButton.waitForExistence(timeout: Self.timeout))
        unsaveButton.tap()
        XCTAssertTrue(saveButton.waitForExistence(timeout: Self.timeout))
        XCTAssertNotEqual(word("koffie").value as? String, "Saved")
    }

    #if os(iOS)
    func testLongPressDragSelectsPhrase() {
        launchApp()
        openStory(Stories.market)
        let start = word("haar"), end = word("markt")
        XCTAssertTrue(start.waitForExistence(timeout: Self.timeout))
        start.press(forDuration: 0.6, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(popover.waitForExistence(timeout: Self.timeout))
        assertTranslation("EN(haar oma naar de markt)")
        for token in ["haar", "oma", "markt"] {
            XCTAssertTrue(word(token).isSelected, "\(token) should be selected")
        }
        XCTAssertFalse(word("kopen").isSelected)
        XCTAssertFalse(word("Sanne").isSelected)
    }

    /// Regression: a drag gesture once stopped the reader's ScrollView from scrolling on iOS.
    func testSwipeScrollsTheReaderWithoutSelecting() {
        // Large text so the sample page overflows the screen.
        launchApp(arguments: ["-readerFontSize", "40"])
        openStory(Stories.market)
        let first = word("Elke")
        XCTAssertTrue(first.waitForExistence(timeout: Self.timeout))
        let before = first.frame.minY
        app.scrollViews.firstMatch.swipeUp()
        XCTAssertLessThan(first.frame.minY, before - 50, "The page should scroll up")
        XCTAssertFalse(popover.exists, "A swipe must scroll, not select")
    }
    #endif

    func testTapOnBlankSpaceBetweenParagraphsClosesPopover() {
        launchApp()
        openStory(Stories.market)
        // "sinaasappel" ends the first paragraph, so its popover sits above it and the gap between
        // the paragraphs stays clear.
        tapWord("sinaasappel")
        let lastOfFirst = word("sinaasappel"), firstOfSecond = word("Na")
        XCTAssertTrue(firstOfSecond.exists)
        let gapY = (lastOfFirst.frame.maxY + firstOfSecond.frame.minY) / 2
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.midX, dy: gapY))
            .tap()
        XCTAssertTrue(waitForDisappearance(popover), "Tapping blank space should close the popover")
        XCTAssertFalse(word("sinaasappel").isSelected)
    }

    func testTapBelowTheTextClosesPopover() {
        launchApp()
        openStory(Stories.market)
        tapWord("markt")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        XCTAssertTrue(waitForDisappearance(popover, timeout: 3))
    }

    func testPageNavigation() {
        launchApp()
        openStory(Stories.twoPages)
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(word("eerste").exists)
        let previous = app.buttons["Previous Page"], next = app.buttons["Next Page"]
        XCTAssertFalse(previous.isEnabled)

        next.tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(word("tweede").waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(next.isEnabled)

        previous.tap()
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(word("eerste").waitForExistence(timeout: Self.timeout))
    }

    func testChangingPageClosesPopover() {
        launchApp()
        openStory(Stories.twoPages)
        tapWord("eerste")
        app.buttons["Next Page"].tap()
        XCTAssertTrue(waitForDisappearance(popover))
    }

}
