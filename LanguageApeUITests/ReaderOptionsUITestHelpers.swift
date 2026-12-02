import XCTest

/// The reader's "…" menu ("Reader Options"): original photo, appearance, add page, edit pages.
extension UITestCase {
    var readerOptionsButton: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'readerOptions' OR label == 'Reader Options'"))
            .firstMatch
    }

    /// Open the gear menu in the reader's toolbar.
    func openReaderOptions(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(readerOptionsButton.waitForExistence(timeout: Self.timeout), "No Reader Options menu",
                      file: file, line: line)
        readerOptionsButton.tap()
    }

    /// Open the gear menu and choose `item` (e.g. "Edit Pages", "Original Photo", "Appearance").
    func chooseReaderOption(_ item: String, file: StaticString = #filePath, line: UInt = #line) {
        openReaderOptions(file: file, line: line)
        let button = app.buttons[item].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: Self.timeout), "No \(item) in Reader Options",
                      file: file, line: line)
        button.tap()
    }

    /// Close an open menu without choosing anything.
    func dismissMenu() {
        #if os(iOS)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        #else
        app.typeKey(.escape, modifierFlags: [])
        #endif
    }
}
