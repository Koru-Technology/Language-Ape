import XCTest

/// Reading themes and fonts: the global setting in Settings and per-story overrides.
final class AppearanceUITests: UITestCase {
    private var readerPage: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "readerPage").firstMatch
    }

    private func assertReader(themeAndFont prefix: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(readerPage.waitForExistence(timeout: Self.timeout), "No reader page", file: file, line: line)
        let value = readerPage.value as? String ?? ""
        XCTAssertTrue(value.hasPrefix(prefix), "Reader appearance was \"\(value)\"", file: file, line: line)
    }

    /// Pick `option` from a menu-style picker or submenu labelled `label` (which may include its current value).
    private func choose(_ option: String, in label: String, file: StaticString = #filePath, line: UInt = #line) {
        let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: Self.timeout), "No \(label) menu", file: file, line: line)
        picker.tap()
        let item = app.buttons[option].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: Self.timeout), "No \(option) option", file: file, line: line)
        item.tap()
    }

    @MainActor
    func testDefaultAppearance() {
        launchApp()
        openStory(Stories.market)
        assertReader(themeAndFont: "Match System, New York")
    }

    #if os(iOS)
    @MainActor
    func testSettingsThemeAndFontApplyToEveryStory() {
        launchApp()
        tapToolbarButton("Settings")
        choose("Book", in: "Theme")
        choose("San Francisco", in: "Font")
        app.buttons["Done"].firstMatch.tap()

        openStory(Stories.market)
        assertReader(themeAndFont: "Book, San Francisco")
    }

    @MainActor
    func testStoryOverrideFromTheReader() {
        launchApp()
        openStory(Stories.market)
        chooseReaderOption("Appearance")
        choose("Dark", in: "Theme")
        assertReader(themeAndFont: "Dark")

        // Other stories keep the default.
        openSidebarItem("Library")
        openStory(Stories.seaside)
        assertReader(themeAndFont: "Match System")
    }

    @MainActor
    func testStoryOverrideFromTheLibrary() {
        launchApp()
        let row = app.staticTexts[Stories.seaside]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout))
        showContextMenu(on: row)
        app.buttons["Appearance"].firstMatch.tap()
        choose("Book", in: "Theme")
        openStory(Stories.seaside)
        assertReader(themeAndFont: "Book")
    }
    #endif
}
