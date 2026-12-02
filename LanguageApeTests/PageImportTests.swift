import Testing
@testable import LanguageApe

struct PageImportTests {
    // MARK: - defaultTitle

    @Test func defaultTitleUsesFirstLineAndTruncates() {
        #expect(PageImport.defaultTitle(from: "\n  El viaje  \nSegunda línea", usesSpaces: true) == "El viaje")
        let long = String(repeating: "palabra ", count: 20)
        let title = PageImport.defaultTitle(from: long, usesSpaces: true)
        #expect(title.hasSuffix("…"))
        #expect(title.count <= 61)
        #expect(!title.contains("palabra palabr…"))   // cut at a word boundary
    }

    @Test func defaultTitleCutsJapaneseByCharacters() {
        let long = String(repeating: "日本語の文章", count: 20)
        let title = PageImport.defaultTitle(from: long, usesSpaces: false)
        #expect(title.hasSuffix("…"))
        #expect(title.count == 61)
    }

    @Test func defaultTitleOfEmptyTextIsEmpty() {
        #expect(PageImport.defaultTitle(from: "  \n\n ", usesSpaces: true) == "")
    }

    // MARK: - clean: first page of a new story

    @Test func firstPageUsesVisionTitleAndRemovesIt() {
        let page = RecognizedPage(text: "El viaje largo\n\nMaría salió de casa temprano.\n\nLlovía mucho.",
                                  title: "El viaje largo")
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: nil, usesSpaces: true)
        #expect(result.suggestedTitle == "El viaje largo")
        #expect(result.text == "María salió de casa temprano.\n\nLlovía mucho.")
    }

    @Test func firstPageDetectsShortHeadingWithoutVisionTitle() {
        let page = RecognizedPage(text: "Capítulo uno\n\nMaría salió de casa temprano.\n\n3", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: nil, usesSpaces: true)
        #expect(result.suggestedTitle == "Capítulo uno")
        #expect(result.text == "María salió de casa temprano.")
    }

    @Test func firstPageSentenceIsKeptAndBecomesTitle() {
        let page = RecognizedPage(text: "Era una noche oscura.\n\nNadie sabía nada.", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: nil, usesSpaces: true)
        #expect(result.text == "Era una noche oscura.\n\nNadie sabía nada.")
        #expect(result.suggestedTitle == "Era una noche oscura.")
    }

    @Test func firstPageIgnoresStoryTitleArgument() {
        // Only a detected heading is removed on the first page, never a paragraph that merely
        // matches whatever is in the title field.
        let page = RecognizedPage(text: "Era una noche oscura.\n\nNadie sabía nada.", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: "Nadie sabía nada",
                                      usesSpaces: true)
        #expect(result.text == "Era una noche oscura.\n\nNadie sabía nada.")
    }

    @Test func firstPageSkipsLeadingPageNumberForTitle() {
        let page = RecognizedPage(text: "1\n\nEen dag aan zee\n\nOp zondag fietsen ze naar het strand.", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: nil, usesSpaces: true)
        #expect(result.suggestedTitle == "Een dag aan zee")
        #expect(result.text == "Op zondag fietsen ze naar het strand.")
    }

    // MARK: - clean: later pages

    @Test func laterPageRemovesStoryTitleAndPageNumbers() {
        let page = RecognizedPage(text: "EL VIAJE\n\nLa lluvia no paraba.\n\n- 14 -", title: "EL VIAJE")
        let result = PageImport.clean(page, isFirstPageOfNewStory: false, storyTitle: "El viaje", usesSpaces: true)
        #expect(result.suggestedTitle == nil)
        #expect(result.text == "La lluvia no paraba.")
    }

    @Test func laterPageWithoutTitleOnlyRemovesPageNumbers() {
        let page = RecognizedPage(text: "Página 7\n\nCapítulo dos\n\nLa lluvia no paraba.", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: false, storyTitle: nil, usesSpaces: true)
        #expect(result.text == "Capítulo dos\n\nLa lluvia no paraba.")
    }

    @Test func laterPageKeepsEverythingWhenOnlyClutter() {
        let page = RecognizedPage(text: "12", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: false, storyTitle: nil, usesSpaces: true)
        #expect(result.text == "12")
    }

    // MARK: - Japanese

    @Test func japaneseFirstPage() {
        let page = RecognizedPage(text: "公園の朝\n\n毎朝、私は近くの公園を散歩します。\n\n１２", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: true, storyTitle: nil, usesSpaces: false)
        #expect(result.suggestedTitle == "公園の朝")
        #expect(result.text == "毎朝、私は近くの公園を散歩します。")
        #expect(!result.text.contains(" "))
    }

    @Test func japaneseLaterPageRemovesTitleAndPageMarker() {
        let page = RecognizedPage(text: "公園の朝\n\n散歩のあと、パンを買います。\n\n12頁", title: nil)
        let result = PageImport.clean(page, isFirstPageOfNewStory: false, storyTitle: "公園の朝", usesSpaces: false)
        #expect(result.text == "散歩のあと、パンを買います。")
    }
}
