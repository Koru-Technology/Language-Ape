import XCTest

/// The New Story menu's file and article-link imports. (Fetching a real article needs the network,
/// so `ArticleImporterTests` covers extraction with offline pages.)
final class ImportMenuUITests: UITestCase {
    private func openNewStoryMenu() {
        launchApp()
        tapToolbarButton("New Story")
    }

    @MainActor
    func testNewStoryOffersFilesAndLinks() {
        openNewStoryMenu()
        for item in ["Choose Photos", "Import File…", "Article Link…"] {
            XCTAssertTrue(app.buttons[item].firstMatch.waitForExistence(timeout: Self.timeout), "No \(item)")
        }
    }

    @MainActor
    func testArticleLinkNeedsAWebAddress() {
        openNewStoryMenu()
        app.buttons["Article Link…"].firstMatch.tap()
        let field = app.textFields["articleLinkField"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: Self.timeout), "No link field")
        let importButton = app.buttons["articleLinkImport"].firstMatch
        XCTAssertFalse(importButton.isEnabled)

        field.tap()
        field.typeText("geen link")
        XCTAssertFalse(importButton.isEnabled, "Plain text isn't a link")

        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
        field.typeText("nos.nl/artikel/123")
        XCTAssertTrue(importButton.isEnabled, "A link without https:// is fine")

        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(waitForDisappearance(field))
    }
}
