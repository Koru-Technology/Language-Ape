import XCTest

/// The Dutch translation pack: the welcome screen until it's installed, and the reader's
/// not-installed and error cases.
final class LanguageUITests: UITestCase {
    func testMissingPackShowsWelcomeAndDownload() {
        launchApp(packs: .downloadable)
        XCTAssertTrue(app.staticTexts["Welcome to Language Ape"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts[Stories.market].exists, "The library waits for the pack")

        let download = app.buttons["Download Dutch"]
        XCTAssertTrue(download.exists)
        download.tap()
        // The install sheet explains the pack and offers the system download.
        XCTAssertTrue(app.buttons["Download"].waitForExistence(timeout: Self.timeout))
        let notNow = app.buttons["Not Now"]
        XCTAssertTrue(notNow.exists)
        notNow.tap()
        XCTAssertTrue(waitForDisappearance(notNow))
        XCTAssertTrue(app.staticTexts["Welcome to Language Ape"].exists)
    }

    func testUnsupportedPackExplainsDutchIsUnavailable() {
        launchApp(packs: .unsupported)
        XCTAssertTrue(app.staticTexts["Dutch isn't available"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.buttons["Download Dutch"].exists)
        XCTAssertFalse(app.staticTexts[Stories.market].exists)
    }

    func testInstalledPackGoesStraightToLibrary() {
        launchApp()
        XCTAssertTrue(app.staticTexts[Stories.market].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["Welcome to Language Ape"].exists)
    }

    func testTranslationPackMissingWhileReadingOffersInstall() {
        launchApp(translation: .notInstalled)
        openStory(Stories.market)
        tapWord("markt")
        // The popover says why. The reader also presents the install sheet, but in this mode the
        // pack status is still "installed", so the sheet re-checks and dismisses itself.
        XCTAssertTrue(app.staticTexts["Dutch isn't downloaded."].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(saveButton.exists)
    }

    func testTranslationErrorOffersRetry() {
        launchApp(translation: .error)
        openStory(Stories.market)
        tapWord("markt")
        let retry = app.buttons["Retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["Translation failed."].exists)
        XCTAssertFalse(saveButton.exists, "Nothing to save without a translation")
        retry.tap()
        XCTAssertTrue(retry.waitForExistence(timeout: Self.timeout))
    }
}
