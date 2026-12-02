import XCTest

/// First-run tips, shown once the Dutch pack is installed.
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
        XCTAssertTrue(app.staticTexts[Stories.market].waitForExistence(timeout: Self.timeout))
    }

    func testSkipClosesTips() {
        launchApp(onboarding: true)
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: Self.timeout))
        app.buttons["Skip"].tap()
        XCTAssertTrue(waitForDisappearance(app.staticTexts["Tap a word"]))
        XCTAssertTrue(app.staticTexts[Stories.market].waitForExistence(timeout: Self.timeout))
    }

    func testTipsWaitForTheDutchPack() {
        launchApp(packs: .downloadable, onboarding: true)
        XCTAssertTrue(app.staticTexts["Welcome to Language Ape"].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["Tap a word"].exists, "Tips wait until Dutch is installed")
    }

    func testShowTipsFromToolbar() {
        launchApp()
        XCTAssertTrue(app.staticTexts[Stories.market].waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(app.staticTexts["Tap a word"].exists)
        tapToolbarButton("Show Tips")
        XCTAssertTrue(app.staticTexts["Tap a word"].waitForExistence(timeout: Self.timeout))
    }
}
