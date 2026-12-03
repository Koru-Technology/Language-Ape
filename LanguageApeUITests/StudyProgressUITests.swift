import XCTest

/// The Study List's Learning / Known split, and marking a word as known by hand.
final class StudyProgressUITests: UITestCase {
    private var filter: XCUIElement { app.segmentedControls["studyListFilter"].firstMatch }

    @MainActor
    func testFilterSeparatesLearningAndKnownWords() {
        launchApp(seed: false, studyWords: true)
        openSidebarItem("Study List")

        // Learning by default: "strand" (3-day Anki interval), not "fiets" (30 days).
        XCTAssertTrue(app.staticTexts["strand"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["fiets"].exists)

        XCTAssertTrue(filter.waitForExistence(timeout: Self.timeout))
        filter.buttons["Known"].tap()
        XCTAssertTrue(app.staticTexts["fiets"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["strand"].exists)

        filter.buttons["All"].tap()
        XCTAssertTrue(app.staticTexts["strand"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["fiets"].exists)
    }

    @MainActor
    func testMarkAsKnownMovesTheWord() {
        launchApp(seed: false, studyWords: true)
        openSidebarItem("Study List")
        let strand = app.staticTexts["strand"].firstMatch
        XCTAssertTrue(strand.waitForExistence(timeout: Self.timeout))
        strand.tap()

        // Progress is the last section; the sheet opens at half height on iPhone.
        let translation = app.descendants(matching: .any).matching(identifier: "savedWordTranslation").firstMatch
        XCTAssertTrue(translation.waitForExistence(timeout: Self.timeout))
        #if os(iOS)
        app.swipeUp()
        #endif
        let markKnown = app.buttons["Mark as Known"].firstMatch
        XCTAssertTrue(markKnown.waitForExistence(timeout: Self.timeout))
        let status = app.staticTexts["savedWordStatus"].firstMatch
        XCTAssertTrue(status.exists)
        // LabeledContent reads as one element: "Status, Learning".
        XCTAssertTrue(status.label.hasSuffix("Learning"), status.label)
        markKnown.tap()
        XCTAssertTrue(app.buttons["Back to Learning"].firstMatch.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(status.label.hasSuffix("Known"), status.label)
        XCTAssertTrue(app.buttons["Follow Anki"].firstMatch.exists, "the word is in Anki, so its progress can take over again")
        app.buttons["Done"].firstMatch.tap()

        XCTAssertTrue(app.staticTexts["Nothing Left to Learn"].waitForExistence(timeout: Self.timeout))
    }
}
