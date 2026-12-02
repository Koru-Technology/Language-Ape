import XCTest

/// The reader's quiet chrome: one options menu and the comprehension bar.
final class ReaderChromeUITests: UITestCase {
    private var comprehensionBar: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "comprehensionBar").firstMatch
    }

    private func comprehension(file: StaticString = #filePath, line: UInt = #line) -> String {
        XCTAssertTrue(comprehensionBar.waitForExistence(timeout: Self.timeout), "No comprehension bar",
                      file: file, line: line)
        return comprehensionBar.value as? String ?? comprehensionBar.label
    }

    @MainActor
    func testToolbarHasOnlyTheOptionsMenu() {
        launchApp()
        openStory(Stories.twoPages)
        XCTAssertTrue(readerOptionsButton.waitForExistence(timeout: Self.timeout))
        for old in ["Original Photo", "Appearance", "Add Page", "Edit Pages"] {
            XCTAssertFalse(app.navigationBars.buttons[old].exists, "\(old) should be inside Reader Options")
        }
        openReaderOptions()
        for item in ["Original Photo", "Appearance", "Add Page", "Edit Pages"] {
            XCTAssertTrue(app.buttons[item].firstMatch.waitForExistence(timeout: Self.timeout),
                          "\(item) missing from Reader Options")
        }
        dismissMenu()
    }

    @MainActor
    func testAddPageOffersImportChoices() {
        launchApp()
        openStory(Stories.market)
        chooseReaderOption("Add Page")
        XCTAssertTrue(app.buttons["Choose Photos"].firstMatch.waitForExistence(timeout: Self.timeout))
        dismissMenu()
    }

    @MainActor
    func testComprehensionDropsWhenAWordIsSaved() {
        launchApp()
        openStory(Stories.market)
        XCTAssertEqual(comprehension(), "100%")
        tapWord("markt")
        assertTranslation("EN(markt)")
        let star = app.buttons["star"].firstMatch
        XCTAssertTrue(star.waitForExistence(timeout: Self.timeout))
        star.tap()
        let dropped = expectation(for: NSPredicate(format: "value != '100%'"), evaluatedWith: comprehensionBar)
        XCTAssertEqual(XCTWaiter.wait(for: [dropped], timeout: Self.timeout), .completed,
                       "Comprehension stayed at \(comprehension())")
        XCTAssertTrue(comprehensionBar.label.hasSuffix("comprehension"))
    }
}
