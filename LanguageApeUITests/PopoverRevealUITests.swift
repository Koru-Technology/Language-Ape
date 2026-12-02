import XCTest

/// Settings › Tapping a Word: the popover hides the translation behind a book button (the default
/// for users), or shows it right away (the default in UI tests).
final class PopoverRevealUITests: UITestCase {
    private var grammarLine: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "insightHeadword").firstMatch
    }

    @MainActor
    func testTapShowsOnlyStarAndBook() {
        launchApp(revealHidden: true)
        openStory(Stories.market)
        tapWord("markt")
        XCTAssertTrue(revealButton.waitForExistence(timeout: Self.timeout), "No book button")
        XCTAssertTrue(saveButton.exists, "The star shows before revealing")
        XCTAssertFalse(translationText.exists, "The translation stays hidden")
        XCTAssertFalse(grammarLine.exists, "Details stay hidden")
    }

    @MainActor
    func testBookRevealsTranslationAndDetails() {
        launchApp(revealHidden: true)
        openStory(Stories.market)
        tapWord("markt")
        XCTAssertTrue(revealButton.waitForExistence(timeout: Self.timeout))
        revealButton.tap()
        assertTranslation("EN(markt)")
        XCTAssertTrue(grammarLine.waitForExistence(timeout: Self.timeout), "Details show after revealing")
        XCTAssertFalse(revealButton.exists)
    }

    @MainActor
    func testNextTapHidesAgain() {
        launchApp(revealHidden: true)
        openStory(Stories.market)
        tapWord("markt")
        XCTAssertTrue(revealButton.waitForExistence(timeout: Self.timeout))
        revealButton.tap()
        assertTranslation("EN(markt)")
        tapWord("oma")
        XCTAssertTrue(revealButton.waitForExistence(timeout: Self.timeout), "A new word starts hidden again")
        XCTAssertFalse(translationText.exists)
    }

    @MainActor
    func testStarWorksBeforeRevealing() {
        launchApp(revealHidden: true)
        openStory(Stories.market)
        tapWord("markt")
        XCTAssertTrue(saveButton.waitForExistence(timeout: Self.timeout))
        saveButton.tap()
        XCTAssertTrue(unsaveButton.waitForExistence(timeout: Self.timeout), "Added to the study list")
        XCTAssertFalse(translationText.exists, "Saving doesn't reveal the translation")
        XCTAssertEqual(word("markt").value as? String, "Saved")
    }

    #if os(iOS)
    @MainActor
    func testDragSelectionStartsHidden() {
        launchApp(revealHidden: true)
        openStory(Stories.market)
        let start = word("naar"), end = word("markt")
        XCTAssertTrue(start.waitForExistence(timeout: Self.timeout))
        start.press(forDuration: 0.6, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(revealButton.waitForExistence(timeout: Self.timeout), "No book button after a drag")
        XCTAssertFalse(translationText.exists)
        revealButton.tap()
        assertTranslation("EN(naar de markt)")
    }

    @MainActor
    func testSettingsSwitchesToShowingRightAway() {
        launchApp(revealHidden: true)
        tapToolbarButton("Settings")
        let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'When I tap a word'")).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: Self.timeout), "No reveal setting")
        picker.tap()
        let immediate = app.buttons["Show translation right away"].firstMatch
        XCTAssertTrue(immediate.waitForExistence(timeout: Self.timeout))
        immediate.tap()
        app.buttons["Done"].firstMatch.tap()

        openStory(Stories.market)
        tapWord("markt")
        assertTranslation("EN(markt)")
        XCTAssertFalse(revealButton.exists)
    }
    #endif
}
