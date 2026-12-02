import XCTest

/// The original page photo: beside the text on wide screens, in a sheet on iPhone.
final class PhotoPanelUITests: UITestCase {
    private var photoButton: XCUIElement { app.buttons["Original Photo"].firstMatch }

    func testOriginalPhotoOpens() {
        launchApp()
        openStory(Stories.twoPages)
        XCTAssertTrue(word("eerste").waitForExistence(timeout: Self.timeout))
        chooseReaderOption("Original Photo")

        let image = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Original photo of page 1'")).firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: Self.timeout), "Original photo not shown")

        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            // Wide screen: the photo sits beside the text, which stays readable and tappable.
            XCTAssertTrue(app.otherElements["originalPhotoPanel"].exists || image.exists)
            XCTAssertTrue(word("eerste").exists, "Text should stay visible beside the photo")
            chooseReaderOption("Hide Original Photo")
            XCTAssertTrue(waitForDisappearance(image), "Toggling the button should hide the panel")
        } else {
            // iPhone: a sheet with a Done button.
            app.buttons["Done"].firstMatch.tap()
            XCTAssertTrue(waitForDisappearance(image))
        }
        #endif
    }

    func testNoPhotoButtonWithoutPhoto() {
        launchApp()
        openStory(Stories.market)
        XCTAssertTrue(word("markt").waitForExistence(timeout: Self.timeout))
        openReaderOptions()
        XCTAssertTrue(app.buttons["Edit Pages"].firstMatch.waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(photoButton.exists, "No Original Photo item for a page without a photo")
        dismissMenu()
    }
}
