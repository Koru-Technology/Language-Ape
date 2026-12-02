import XCTest

/// First-run tips, shown once the study language is ready.
final class OnboardingUITests: UITestCase {
    func testTipsShowOnFirstRunAndCanBeFinished() {
        launchApp(onboarding: true)
        XCTAssertTrue(app.staticTexts["Tap a word"].waitForExistence(timeout: Self.timeout))
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["Select a phrase"].waitForExistence(timeout: Self.timeout))
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["Save what you want to remember"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.buttons["Skip"].exists)
        app.buttons["Get Started"].tap()

        XCTAssertTrue(waitForDisappearance(app.staticTexts["Save what you want to remember"]))
        XCTAssertTrue(app.staticTexts[Stories.spanish].waitForExistence(timeout: Self.timeout))
    }

    func testSkipClosesTips() {
        launchApp(onboarding: true)
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: Self.timeout))
        app.buttons["Skip"].tap()
        XCTAssertTrue(waitForDisappearance(app.staticTexts["Tap a word"]))
        XCTAssertTrue(app.staticTexts[Stories.spanish].waitForExistence(timeout: Self.timeout))
    }

    func testTipsWaitForLanguageChoice() {
        launchApp(language: nil, onboarding: true)
        XCTAssertTrue(app.staticTexts["Welcome to Language Ape"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["Tap a word"].exists)
        element(labelContaining: "Dutch", in: app.buttons).tap()
        XCTAssertTrue(app.staticTexts["Tap a word"].waitForExistence(timeout: Self.timeout))
    }

    func testShowTipsFromLanguageMenu() {
        launchApp()
        XCTAssertTrue(app.staticTexts[Stories.spanish].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["Tap a word"].exists)
        XCTAssertTrue(languagePicker.waitForExistence(timeout: Self.timeout))
        languagePicker.tap()
        let showTips = app.buttons["Show Tips"].firstMatch
        XCTAssertTrue(showTips.waitForExistence(timeout: Self.timeout))
        showTips.tap()
        XCTAssertTrue(app.staticTexts["Tap a word"].waitForExistence(timeout: Self.timeout))
    }
}
