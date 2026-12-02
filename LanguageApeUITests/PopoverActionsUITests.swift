import XCTest

/// The popover's action row: speak, translate the whole sentence, look up in the dictionary.
final class PopoverActionsUITests: UITestCase {
    var speakButton: XCUIElement { app.descendants(matching: .any)["speakButton"].firstMatch }
    var sentenceButton: XCUIElement { app.buttons["translateSentenceButton"].firstMatch }
    var lookUpButton: XCUIElement { app.buttons["lookUpButton"].firstMatch }
    var sentenceText: XCUIElement { app.staticTexts["sentenceTranslationText"].firstMatch }

    /// Launch with the dictionary forced on or off (`UITEST_DICTIONARY`), since simulators differ in
    /// which dictionaries they have.
    private func launch(dictionary: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launchEnvironment = ["UITEST_DICTIONARY": dictionary]
        app.launch()
        self.app = app
    }

    private func openMarkt() {
        openStory(Stories.market)
        tapWord("markt")
        assertTranslation("EN(markt)")
    }

    func testActionButtonsAppearUnderTheTranslation() {
        launch(dictionary: "always")
        openMarkt()
        XCTAssertTrue(speakButton.waitForExistence(timeout: Self.timeout), "Speak button missing")
        XCTAssertTrue(sentenceButton.exists, "Translate Sentence button missing")
        XCTAssertTrue(lookUpButton.exists, "Look Up button missing")
        XCTAssertEqual(sentenceButton.label, "Translate Sentence")
        XCTAssertEqual(lookUpButton.label, "Look Up")

        // Speaking must not disturb the popover (audio itself isn't asserted).
        speakButton.tap()
        XCTAssertTrue(popover.exists)
        XCTAssertEqual(translationText.label, "EN(markt)")
    }

    func testTranslateSentenceShowsAndHidesIt() {
        launch(dictionary: "never")
        openMarkt()
        XCTAssertTrue(sentenceButton.waitForExistence(timeout: Self.timeout))
        sentenceButton.tap()

        XCTAssertTrue(sentenceText.waitForExistence(timeout: Self.timeout), "No sentence translation")
        let label = sentenceText.label
        XCTAssertTrue(label.hasPrefix("EN(Elke zaterdagochtend"), "Sentence translation: \(label)")
        XCTAssertTrue(label.contains("met haar oma naar de markt"), "Sentence translation: \(label)")
        XCTAssertFalse(label.contains("kopen"), "Only the selected word's sentence: \(label)")
        XCTAssertEqual(translationText.label, "EN(markt)", "The word translation stays")

        let hide = app.buttons["translateSentenceButton"].firstMatch
        XCTAssertEqual(hide.label, "Hide Sentence Translation")
        hide.tap()
        XCTAssertTrue(waitForDisappearance(sentenceText))
    }

    func testNewSelectionStartsWithoutSentenceTranslation() {
        launch(dictionary: "never")
        openMarkt()
        sentenceButton.tap()
        XCTAssertTrue(sentenceText.waitForExistence(timeout: Self.timeout))
        // A word in the second paragraph that the expanded popover doesn't cover.
        let covered = popover.frame
        let candidates = ["koffie", "plein", "melk", "mensen", "kijken", "café", "warme"]
        guard let target = candidates.first(where: { word($0).exists && !word($0).frame.intersects(covered) }) else {
            return XCTFail("The popover covers every candidate word")
        }
        tapWord(target)
        assertTranslation("EN(\(target))")
        XCTAssertTrue(waitForDisappearance(sentenceText))
    }

    func testLookUpHiddenWithoutADefinition() {
        launch(dictionary: "never")
        openMarkt()
        XCTAssertTrue(speakButton.waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(lookUpButton.exists)
    }

    #if os(iOS)
    func testLookUpOpensTheSystemDictionary() {
        launch(dictionary: "always")
        openMarkt()
        XCTAssertTrue(lookUpButton.waitForExistence(timeout: Self.timeout))
        lookUpButton.tap()
        #if targetEnvironment(simulator)
        // The Simulator can't show the system dictionary UI (UIReferenceLibraryViewController presents
        // nothing there, even for English words), so only check the reader is unaffected.
        XCTAssertTrue(popover.waitForExistence(timeout: Self.timeout))
        XCTAssertEqual(translationText.label, "EN(markt)")
        #else
        // On a device the dictionary page appears. It's a remote view controller hosted by the system,
        // so its own buttons aren't in the app's accessibility tree (and are in the system language).
        // Check that it covers the reader, then swipe it away.
        let word = self.word("markt")
        let covered = expectation(for: NSPredicate(format: "hittable == false"), evaluatedWith: word)
        XCTAssertEqual(XCTWaiter.wait(for: [covered], timeout: Self.timeout), .completed, "Dictionary didn't appear")
        // The sheet's close (X) button sits at the top right of the dictionary page.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.905, dy: 0.115)).tap()
        let uncovered = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: word)
        XCTAssertEqual(XCTWaiter.wait(for: [uncovered], timeout: Self.timeout), .completed, "Dictionary didn't close")
        XCTAssertTrue(popover.exists, "The popover is still there after closing the dictionary")
        #endif
    }
    #endif
}
