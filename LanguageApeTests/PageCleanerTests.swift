import Testing
@testable import LanguageApe

@Suite struct PageCleanerTests {
    @Test(arguments: ["12", "- 12 -", "(12)", "— 7 —", "Página 12", "pág. 3", "Page 4", "p. 9",
                      "blz. 21", "１２", "12 / 240", "12頁"])
    func recognizesPageNumbers(_ text: String) {
        #expect(PageCleaner.isPageNumber(text))
    }

    @Test(arguments: ["12 de octubre", "Capítulo 12", "El 3 de mayo llegó.", "Hoofdstuk 2", "Página web"])
    func ordinaryTextIsNotAPageNumber(_ text: String) {
        #expect(!PageCleaner.isPageNumber(text))
    }

    @Test func removesTitleAndPageNumbersFromEdges() {
        let page = ["EL PRINCIPITO", "Cuando yo tenía seis años vi una magnífica lámina.", "Mostré mi obra maestra.", "- 7 -"]
        #expect(PageCleaner.clean(page, title: "El principito") ==
                ["Cuando yo tenía seis años vi una magnífica lámina.", "Mostré mi obra maestra."])
    }

    @Test func runningHeaderWithPageNumberMatchesTitle() {
        let page = ["12   El Principito", "Era una noche oscura y tormentosa en el desierto."]
        #expect(PageCleaner.clean(page, title: "El principito") == ["Era una noche oscura y tormentosa en el desierto."])
    }

    @Test func neverRemovesBodyText() {
        let page = ["Primera frase del cuento, que es bastante larga.", "El principito"]
        // Title only removed at the edges; here it's the last paragraph, which counts as an edge,
        // but the first paragraph is body text and must stay.
        #expect(PageCleaner.clean(page, title: "El principito").first == page[0])
        // A short sentence used as the title is not removed.
        #expect(PageCleaner.clean(["Era una noche oscura.", "Llovía."], title: "Era una noche oscura.") ==
                ["Era una noche oscura.", "Llovía."])
    }

    @Test func titleInTheMiddleIsKept() {
        let page = ["Primer párrafo del texto.", "El principito", "Último párrafo del texto."]
        #expect(PageCleaner.clean(page, title: "El principito") == page)
    }

    @Test func cleaningEverythingReturnsOriginal() {
        #expect(PageCleaner.clean(["12"], title: nil) == ["12"])
    }

    @Test func japaneseTitleAndPageNumber() {
        let page = ["星の王子さま", "六つのとき、ぼくはすばらしい絵を見た。", "１２"]
        #expect(PageCleaner.clean(page, title: "星の王子さま") == ["六つのとき、ぼくはすばらしい絵を見た。"])
    }

    @Test func detectsHeadingButNotSentence() {
        #expect(PageCleaner.detectTitle(in: ["De kleine prins", "Toen ik zes jaar was, zag ik een prachtige plaat."],
                                        visionTitle: nil) == "De kleine prins")
        #expect(PageCleaner.detectTitle(in: ["Toen ik zes jaar was.", "Ik tekende een slang."],
                                        visionTitle: nil) == nil)
        #expect(PageCleaner.detectTitle(in: ["3", "Capítulo uno", "Texto del capítulo."],
                                        visionTitle: nil) == "Capítulo uno")
        #expect(PageCleaner.detectTitle(in: ["Solo un párrafo"], visionTitle: nil) == nil)
    }

    @Test func prefersVisionTitleWhenAtTop() {
        #expect(PageCleaner.detectTitle(in: ["CAPÍTULO I · El viaje", "Texto."], visionTitle: "El viaje") == "El viaje")
    }

    @Test func removesRunningHeadersRepeatedAcrossPages() {
        let pages = [
            ["Capítulo uno · 12", "Texto de la primera página.", "12"],
            ["13 · Capítulo uno", "Texto de la segunda página.", "13"],
            ["Texto de la tercera página.", "Más texto."],
        ]
        let cleaned = PageCleaner.removeRunningHeaders(pages)
        #expect(cleaned[0] == ["Texto de la primera página.", "12"])
        #expect(cleaned[1] == ["Texto de la segunda página.", "13"])
        #expect(cleaned[2] == pages[2])
    }

    @Test(arguments: ["з", "|", "•3", "l"])
    func edgeScrapsAreRemoved(scrap: String) {
        let body = "Un párrafo de texto normal."
        #expect(PageCleaner.clean([body, scrap], title: nil) == [body])
        #expect(PageCleaner.clean([scrap, body], title: nil) == [body])
    }

    @Test func shortJapaneseHeadingIsNotAScrap() {
        #expect(!PageCleaner.isScrap("雪"))
        #expect(!PageCleaner.isScrap("はい"))
        #expect(PageCleaner.clean(["雪", "雪が降っています。"], title: nil) == ["雪", "雪が降っています。"])
    }
}
