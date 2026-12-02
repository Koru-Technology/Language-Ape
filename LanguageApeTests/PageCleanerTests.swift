import Testing
@testable import LanguageApe

@Suite struct PageCleanerTests {
    @Test(arguments: ["12", "- 12 -", "(12)", "— 7 —", "Pagina 12", "pag. 3", "Page 4", "p. 9",
                      "blz. 21", "Blz 21", "bladzijde 4", "12 / 240"])
    func recognizesPageNumbers(_ text: String) {
        #expect(PageCleaner.isPageNumber(text))
    }

    @Test(arguments: ["12 oktober", "Hoofdstuk 12", "Op 3 mei kwam hij.", "Hoofdstuk 2", "Pagina's lezen", "1 euro"])
    func ordinaryTextIsNotAPageNumber(_ text: String) {
        #expect(!PageCleaner.isPageNumber(text))
    }

    @Test func removesTitleAndPageNumbersFromEdges() {
        let page = ["DE KLEINE PRINS", "Toen ik zes jaar was, zag ik een prachtige plaat.", "Ik liet mijn meesterwerk zien.", "- 7 -"]
        #expect(PageCleaner.clean(page, title: "De kleine prins") ==
                ["Toen ik zes jaar was, zag ik een prachtige plaat.", "Ik liet mijn meesterwerk zien."])
    }

    @Test func runningHeaderWithPageNumberMatchesTitle() {
        let page = ["12   De Kleine Prins", "Het was een donkere, stormachtige nacht in de woestijn."]
        #expect(PageCleaner.clean(page, title: "De kleine prins") == ["Het was een donkere, stormachtige nacht in de woestijn."])
    }

    @Test func neverRemovesBodyText() {
        let page = ["De eerste zin van het verhaal, die vrij lang is.", "De kleine prins"]
        // Title only removed at the edges; here it's the last paragraph, which counts as an edge,
        // but the first paragraph is body text and must stay.
        #expect(PageCleaner.clean(page, title: "De kleine prins").first == page[0])
        // A short sentence used as the title is not removed.
        #expect(PageCleaner.clean(["Het was een donkere nacht.", "Het regende."], title: "Het was een donkere nacht.") ==
                ["Het was een donkere nacht.", "Het regende."])
    }

    @Test func titleInTheMiddleIsKept() {
        let page = ["Eerste alinea van de tekst.", "De kleine prins", "Laatste alinea van de tekst."]
        #expect(PageCleaner.clean(page, title: "De kleine prins") == page)
    }

    @Test func cleaningEverythingReturnsOriginal() {
        #expect(PageCleaner.clean(["12"], title: nil) == ["12"])
    }

    @Test func titleMatchIgnoresCaseAndAccents() {
        let page = ["CAFÉ DE ZON", "Het café was druk die ochtend.", "blz. 3"]
        #expect(PageCleaner.clean(page, title: "Cafe de zon") == ["Het café was druk die ochtend."])
    }

    @Test func detectsHeadingButNotSentence() {
        #expect(PageCleaner.detectTitle(in: ["De kleine prins", "Toen ik zes jaar was, zag ik een prachtige plaat."],
                                        visionTitle: nil) == "De kleine prins")
        #expect(PageCleaner.detectTitle(in: ["Toen ik zes jaar was.", "Ik tekende een slang."],
                                        visionTitle: nil) == nil)
        #expect(PageCleaner.detectTitle(in: ["3", "Hoofdstuk een", "Tekst van het hoofdstuk."],
                                        visionTitle: nil) == "Hoofdstuk een")
        #expect(PageCleaner.detectTitle(in: ["Maar één alinea"], visionTitle: nil) == nil)
    }

    @Test func prefersVisionTitleWhenAtTop() {
        #expect(PageCleaner.detectTitle(in: ["HOOFDSTUK I · De reis", "Tekst."], visionTitle: "De reis") == "De reis")
    }

    @Test func removesRunningHeadersRepeatedAcrossPages() {
        let pages = [
            ["Hoofdstuk een · 12", "Tekst van de eerste pagina.", "12"],
            ["13 · Hoofdstuk een", "Tekst van de tweede pagina.", "13"],
            ["Tekst van de derde pagina.", "Meer tekst."],
        ]
        let cleaned = PageCleaner.removeRunningHeaders(pages)
        #expect(cleaned[0] == ["Tekst van de eerste pagina.", "12"])
        #expect(cleaned[1] == ["Tekst van de tweede pagina.", "13"])
        #expect(cleaned[2] == pages[2])
    }

    @Test(arguments: ["з", "|", "•3", "l"])
    func edgeScrapsAreRemoved(scrap: String) {
        let body = "Een gewone alinea met tekst."
        #expect(PageCleaner.clean([body, scrap], title: nil) == [body])
        #expect(PageCleaner.clean([scrap, body], title: nil) == [body])
    }

    @Test func scrapsInTheMiddleAreKept() {
        let page = ["Eerste alinea van de tekst.", "Ja", "Laatste alinea van de tekst."]
        #expect(PageCleaner.clean(page, title: nil) == page)
        #expect(!PageCleaner.isScrap("Ja!"))
        #expect(PageCleaner.isScrap(" | "))
    }
}
