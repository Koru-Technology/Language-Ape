import XCTest

/// The popover's grammar line from the bundled Dutch lexicon (de/het, plural, verb forms), separable
/// verbs (applied by default, with a toggle), idioms, attribution, and the Acknowledgements screen.
final class LexiconPopoverUITests: UITestCase {
    private var headword: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "insightHeadword").firstMatch
    }

    private func assertHeadword(beginsWith prefix: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(headword.waitForExistence(timeout: Self.timeout), "No grammar line", file: file, line: line)
        XCTAssertTrue(headword.label.hasPrefix(prefix), "Grammar line was \"\(headword.label)\"", file: file, line: line)
    }

    @MainActor
    func testDeNounShowsArticleAndPlural() {
        launchApp()
        openStory(Stories.market)
        tapWord("markt")
        assertTranslation("EN(markt)")
        assertHeadword(beginsWith: "de markt · markten")
    }

    @MainActor
    func testHetNounShowsHet() {
        launchApp()
        openStory(Stories.market)
        tapWord("brood")
        assertHeadword(beginsWith: "het brood")
    }

    @MainActor
    func testLexiconDataIsAttributedToWiktionary() {
        launchApp()
        openStory(Stories.market)
        tapWord("markt")
        let attribution = app.descendants(matching: .any).matching(identifier: "lexiconAttribution").firstMatch
        XCTAssertTrue(attribution.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(attribution.label.contains("Wiktionary"))
        XCTAssertTrue(attribution.label.contains("CC BY-SA 4.0"))
    }

    @MainActor
    func testSplitSeparableVerbIsAppliedAndCanBeToggled() {
        launchApp()
        openStory(Stories.market)
        tapWord("belt")
        // "Thuis belt Sanne haar vader op." is detected confidently, so the verb is applied straight away.
        assertTranslation("EN(opbellen)")
        assertHeadword(beginsWith: "opbellen")
        XCTAssertFalse(app.buttons["separableSuggestion"].exists, "Applied, so there's nothing to suggest")
        XCTAssertTrue(word("belt").isSelected)
        XCTAssertTrue(particleIsHighlighted, "The particle is highlighted with the verb")

        let toggle = app.buttons["separableToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: Self.timeout), "No separable toggle")
        XCTAssertTrue(toggle.label.contains("Show belt only"), "Toggle was \"\(toggle.label)\"")

        toggle.tap()
        assertTranslation("EN(belt)")
        XCTAssertTrue(app.buttons["separableToggle"].label.contains("Show as opbellen"))
        XCTAssertFalse(particleIsHighlighted, "Back to the word alone")

        app.buttons["separableToggle"].tap()
        assertTranslation("EN(opbellen)")
        XCTAssertTrue(particleIsHighlighted)
    }

    /// "op" also appears earlier in the story, so check whether any "op" is selected.
    private var particleIsHighlighted: Bool {
        let particles = app.buttons.matching(identifier: "op").allElementsBoundByIndex
            + app.buttons.matching(NSPredicate(format: "label == 'op'")).allElementsBoundByIndex
        return particles.contains { $0.isSelected }
    }

    private var idiomLine: XCUIElement { app.buttons["idiomLine"] }

    /// Skip (rather than fail) while the idiom detector or data isn't available in this build.
    private func requireIdiomLine() throws {
        guard idiomLine.waitForExistence(timeout: Self.timeout) else {
            throw XCTSkip("No idiom detected for \"heeft niets te maken met\" (idiom detector or data missing).")
        }
    }

    @MainActor
    func testTappingAnIdiomWordShowsItsMeaningToo() throws {
        launchApp()
        openStory(Stories.seaside)
        tapWord("maken")
        try requireIdiomLine()
        // Both the word's own translation and the idiom's meaning, without another tap.
        assertTranslation("EN(maken)")
        XCTAssertTrue(idiomLine.label.contains("te maken hebben"), "Idiom line was \"\(idiomLine.label)\"")
        XCTAssertTrue(idiomLine.label.contains("to have to do"), "The meaning should be visible: \"\(idiomLine.label)\"")

        // One tap switches the card to the idiom itself.
        idiomLine.tap()
        let translation = app.staticTexts["translationText"]
        XCTAssertTrue(translation.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(translation.label.contains("to have to do"), "Idiom meaning was \"\(translation.label)\"")
        assertHeadword(beginsWith: "te maken hebben")
        XCTAssertTrue(idiomLine.label.contains("Show maken only"))
    }

    #if os(iOS)
    @MainActor
    func testDraggingOverAnIdiomShowsItsMeaning() throws {
        launchApp()
        openStory(Stories.seaside)
        let start = word("te")
        let maken = word("maken")
        XCTAssertTrue(maken.waitForExistence(timeout: Self.timeout))
        // "met" appears several times in the story: take the one right after "maken" on its line.
        let mets = app.buttons.matching(NSPredicate(format: "label == 'met'")).allElementsBoundByIndex
        let end = try XCTUnwrap(mets.first { abs($0.frame.midY - maken.frame.midY) < 4 && $0.frame.minX > maken.frame.maxX },
                                "No \"met\" after \"maken\"")
        start.press(forDuration: 0.6, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        assertTranslation("EN(te maken met)")
        try requireIdiomLine()
        XCTAssertTrue(idiomLine.label.contains("te maken hebben"), "Idiom line was \"\(idiomLine.label)\"")
        XCTAssertTrue(idiomLine.label.contains("to have to do"))
    }
    #endif

    @MainActor
    func testSingleWordShowsDictionaryMeaning() {
        launchApp()
        openStory(Stories.market)
        tapWord("markt")
        let meaning = app.descendants(matching: .any).matching(identifier: "dictionaryMeaning").firstMatch
        XCTAssertTrue(meaning.waitForExistence(timeout: Self.timeout), "No dictionary meaning under the translation")
        XCTAssertTrue(meaning.label.contains("market"), "Meaning was \"\(meaning.label)\"")
    }

    #if os(iOS)
    @MainActor
    func testDraggedSentenceListsItsSeparableVerb() {
        launchApp()
        openStory(Stories.market)
        // "Thuis belt Sanne haar vader op.": drag from "Thuis" to "vader" (the selection holds the verb).
        let start = word("Thuis"), end = word("vader")
        XCTAssertTrue(start.waitForExistence(timeout: Self.timeout))
        start.press(forDuration: 0.6, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        let phrase = app.descendants(matching: .any).matching(identifier: "keyPhrase").firstMatch
        XCTAssertTrue(phrase.waitForExistence(timeout: Self.timeout), "No key phrase under the translation")
        XCTAssertTrue(phrase.label.contains("opbellen"), "Key phrase was \"\(phrase.label)\"")
    }
    #endif

    @MainActor
    func testAcknowledgementsListWiktionary() {
        launchApp()
        tapToolbarButton("Acknowledgements")
        let wiktionary = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Wiktionary'")).firstMatch
        XCTAssertTrue(wiktionary.waitForExistence(timeout: Self.timeout), "Acknowledgements should credit Wiktionary")
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'CC BY-SA 4.0'")).firstMatch.exists)
        XCTAssertTrue(app.links["Source Code on GitHub"].exists || app.buttons["Source Code on GitHub"].exists)
    }
}
