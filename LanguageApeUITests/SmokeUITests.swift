import XCTest

final class SmokeUITests: XCTestCase {
    @MainActor
    func testLaunchesIntoLibrary() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Op de markt"].waitForExistence(timeout: 10))
    }
}
