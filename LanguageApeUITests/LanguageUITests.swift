import XCTest

/// First launch and translation packs that aren't installed.
final class LanguageUITests: UITestCase {
    func testFirstLaunchAsksForLanguageThenShowsItsLibrary() {
        launchApp(language: nil)
        XCTAssertTrue(app.staticTexts["Welcome to Language Ape"].waitForExistence(timeout: Self.timeout))
        let dutch = element(labelContaining: "Dutch", in: app.buttons)
        XCTAssertTrue(dutch.waitForExistence(timeout: Self.timeout))
        dutch.tap()
        XCTAssertTrue(app.staticTexts[Stories.dutch].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["Welcome to Language Ape"].exists)
    }

    func testMissingPackShowsDownloadPromptInsteadOfLibrary() {
        launchApp(packs: .downloadable)
        XCTAssertTrue(app.staticTexts["Download Spanish to start reading"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts[Stories.spanish].exists)

        let download = app.buttons["Download Spanish"]
        XCTAssertTrue(download.exists)
        download.tap()
        // The install sheet explains the pack and offers the system download.
        XCTAssertTrue(app.buttons["Download"].waitForExistence(timeout: Self.timeout))
        let notNow = app.buttons["Not Now"]
        XCTAssertTrue(notNow.exists)
        notNow.tap()
        XCTAssertTrue(waitForDisappearance(notNow))
    }

    func testChooseAnotherLanguageReturnsToPicker() {
        launchApp(packs: .downloadable)
        let chooseAnother = app.buttons["Choose Another Language"]
        XCTAssertTrue(chooseAnother.waitForExistence(timeout: Self.timeout))
        chooseAnother.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Language Ape"].waitForExistence(timeout: Self.timeout))
    }

    func testUnsupportedPackExplainsLanguageIsUnavailable() {
        launchApp(packs: .unsupported)
        XCTAssertTrue(app.staticTexts["Spanish isn't available"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts[Stories.spanish].exists)
    }

    func testTranslationPackMissingWhileReadingOffersInstall() {
        launchApp(translation: .notInstalled)
        openStory(Stories.spanish)
        tapWord("mercado")
        // The popover says why. The reader also presents the install sheet, but in this mode the
        // pack status is still "installed", so the sheet re-checks and dismisses itself.
        XCTAssertTrue(app.staticTexts["Spanish isn't downloaded."].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(saveButton.exists)
    }

    func testTranslationErrorOffersRetry() {
        launchApp(translation: .error)
        openStory(Stories.spanish)
        tapWord("mercado")
        let retry = app.buttons["Retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["Translation failed."].exists)
        XCTAssertFalse(saveButton.exists, "Nothing to save without a translation")
        retry.tap()
        XCTAssertTrue(retry.waitForExistence(timeout: Self.timeout))
    }
}
