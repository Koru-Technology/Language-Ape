import Testing
@testable import LanguageApe

struct PageImportTests {
    // MARK: - defaultTitle

    @Test func defaultTitleUsesFirstLineAndTruncates() {
        #expect(PageImport.defaultTitle(from: "\n  De reis  \nTweede regel") == "De reis")
        let long = String(repeating: "woordje ", count: 20)
        let title = PageImport.defaultTitle(from: long)
        #expect(title.hasSuffix("…"))
        #expect(title.count <= 61)
        #expect(!title.contains("woordje woordj…"))   // cut at a word boundary
    }

    @Test func defaultTitleCutsALongSingleWordByCharacters() {
        let long = String(repeating: "arbeidsongeschiktheid", count: 5)
        let title = PageImport.defaultTitle(from: long)
        #expect(title.hasSuffix("…"))
        #expect(title.count == 61)
    }

    @Test func defaultTitleOfEmptyTextIsEmpty() {
        #expect(PageImport.defaultTitle(from: "  \n\n ") == "")
    }

    // MARK: - clean: first page of a new story

    @Test func firstPageUsesVisionTitleAndRemovesIt() {
        let page = RecognizedPage(text: "De lange reis\n\nMaria ging vroeg van huis.\n\nHet regende hard.",
                                  title: "De lange reis")
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: nil)
        #expect(result.suggestedTitle == "De lange reis")
        #expect(result.text == "Maria ging vroeg van huis.\n\nHet regende hard.")
    }

    @Test func firstPageDetectsShortHeadingWithoutVisionTitle() {
        let page = RecognizedPage(text: "Hoofdstuk een\n\nMaria ging vroeg van huis.\n\n3", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: nil)
        #expect(result.suggestedTitle == "Hoofdstuk een")
        #expect(result.text == "Maria ging vroeg van huis.")
    }

    @Test func firstPageSentenceIsKeptAndBecomesTitle() {
        let page = RecognizedPage(text: "Het was een donkere nacht.\n\nNiemand wist iets.", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: nil)
        #expect(result.text == "Het was een donkere nacht.\n\nNiemand wist iets.")
        #expect(result.suggestedTitle == "Het was een donkere nacht.")
    }

    @Test func firstPageIgnoresStoryTitleArgument() {
        // Only a detected heading is removed on the first page, never a paragraph that merely
        // matches whatever is in the title field.
        let page = RecognizedPage(text: "Het was een donkere nacht.\n\nNiemand wist iets.", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: "Niemand wist iets")
        #expect(result.text == "Het was een donkere nacht.\n\nNiemand wist iets.")
    }

    @Test func firstPageSkipsLeadingPageNumberForTitle() {
        let page = RecognizedPage(text: "1\n\nEen dag aan zee\n\nOp zondag fietsen ze naar het strand.", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: nil)
        #expect(result.suggestedTitle == "Een dag aan zee")
        #expect(result.text == "Op zondag fietsen ze naar het strand.")
    }

    // MARK: - clean: later pages

    @Test func laterPageRemovesStoryTitleAndPageNumbers() {
        let page = RecognizedPage(text: "DE REIS\n\nDe regen hield niet op.\n\n- 14 -", title: "DE REIS")
        let result = PageImport.clean(page, isFirstPageOfNewStory: false, storyTitle: "De reis")
        #expect(result.suggestedTitle == nil)
        #expect(result.text == "De regen hield niet op.")
    }

    @Test func laterPageWithoutTitleOnlyRemovesPageNumbers() {
        let page = RecognizedPage(text: "Blz. 7\n\nHoofdstuk twee\n\nDe regen hield niet op.", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: false, storyTitle: nil)
        #expect(result.text == "Hoofdstuk twee\n\nDe regen hield niet op.")
    }

    @Test func laterPageKeepsEverythingWhenOnlyClutter() {
        let page = RecognizedPage(text: "12", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: false, storyTitle: nil)
        #expect(result.text == "12")
    }
}
