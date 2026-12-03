import Foundation
import Testing
@testable import LanguageApe

/// EPUB books → reader pages.
struct EPUBImporterTests {
    private typealias Chapter = TestEPUB.Chapter

    private func pageTexts(_ book: TestEPUB, wordsPerPage: Int = ImportedDocument.wordsPerPage) throws -> [String] {
        try EPUBImporter.parse(book.data(), wordsPerPage: wordsPerPage).pages.map { $0.text ?? "" }
    }

    @Test func readsTheTitleAndTheSpineInOrder() async throws {
        var book = TestEPUB()
        book.chapters = [
            Chapter(id: "c2", href: "twee.xhtml", body: "<p>Tweede hoofdstuk.</p>", method: .stored),
            Chapter(id: "c1", href: "een.xhtml", body: "<p>Eerste hoofdstuk.</p>", method: .deflated),
        ]
        book.spine = ["c1", "c2"]
        let document = try await EPUBImporter.document(from: book.data())
        #expect(document.title == "De Avonden")
        #expect(document.pages == [.text("Eerste hoofdstuk."), .text("Tweede hoofdstuk.")])
    }

    @Test func aBookWithoutATitleHasNone() throws {
        var book = TestEPUB()
        book.title = nil
        book.chapters = [Chapter(id: "c1", href: "een.xhtml", body: "<p>Tekst.</p>")]
        #expect(try EPUBImporter.parse(book.data()).title == nil)
    }

    @Test func skipsNonLinearItems() throws {
        var book = TestEPUB()
        book.chapters = [
            Chapter(id: "c1", href: "een.xhtml", body: "<p>Lezen.</p>"),
            Chapter(id: "notes", href: "noten.xhtml", body: "<p>Een noot.</p>", linear: false),
            Chapter(id: "c2", href: "twee.xhtml", body: "<p>Verder lezen.</p>"),
        ]
        #expect(try pageTexts(book) == ["Lezen.", "Verder lezen."])
    }

    @Test func resolvesHrefsRelativeToThePackage() throws {
        var book = TestEPUB()
        book.opfPath = "OPS/boek/content.opf"
        book.chapters = [
            Chapter(id: "c1", href: "Text/hoofdstuk%201.xhtml#begin", body: "<p>Eén.</p>"),
            Chapter(id: "c2", href: "../tekst/twee.xhtml", body: "<p>Twee.</p>"),
        ]
        let archive = try ZipArchive(data: book.data())
        #expect(archive.entry(at: "OPS/boek/Text/hoofdstuk 1.xhtml") != nil)
        #expect(archive.entry(at: "OPS/tekst/twee.xhtml") != nil)
        #expect(try pageTexts(book) == ["Eén.", "Twee."])
    }

    @Test func replacesHTMLEntities() throws {
        var book = TestEPUB()
        book.chapters = [Chapter(id: "c1", href: "een.xhtml", body: """
            <p>Het caf&eacute;&nbsp;was open&hellip; &mdash; &euml;n &ldquo;zo&rdquo; &amp; meer&#160;&#x41;&#8217;s.</p>
            <p>Tom & Jerry, &onbekend;weg.</p>
            """)]
        #expect(try pageTexts(book) == ["Het café was open… — ën “zo” & meer A’s.\n\nTom & Jerry, weg."])
    }

    @Test func inlineTagsDontSplitParagraphsAndHeadingsStandAlone() throws {
        var book = TestEPUB()
        book.chapters = [Chapter(id: "c1", href: "een.xhtml", body: """
            <h1 class="titel">Hoofdstuk <span>1</span></h1>
            <p>Een <em>mooi</em> <span class="x"><b>oud</b></span>
               huis<a href="#n1"><sup>1</sup></a>.</p>
            <div><p>Regel één<br/>regel twee.</p></div>
            <blockquote>Een citaat.</blockquote>
            <ul><li>Appel</li><li>Peer</li></ul>
            <table><tr><td>de</td><td>het</td></tr></table>
            """)]
        #expect(try pageTexts(book) == [[
            "Hoofdstuk 1", "Een mooi oud huis1.", "Regel één regel twee.", "Een citaat.", "Appel", "Peer", "de het",
        ].joined(separator: "\n\n")])
    }

    @Test func skipsScriptsNavigationNotesAndPageNumbers() throws {
        var book = TestEPUB()
        book.chapters = [Chapter(id: "c1", href: "een.xhtml", body: """
            <script>var x = 1;</script>
            <nav epub:type="toc"><ol><li><a href="een.xhtml">Een</a></li></ol></nav>
            <p>Tekst<span epub:type="pagebreak" role="doc-pagebreak">12</span> loopt door.</p>
            <aside epub:type="footnote"><p>Een voetnoot.</p></aside>
            <svg xmlns="http://www.w3.org/2000/svg"><text>plaatje</text></svg>
            <p>Einde.</p>
            """)]
        #expect(try pageTexts(book) == ["Tekst loopt door.\n\nEinde."])
    }

    @Test func startsEachChapterOnANewPage() throws {
        let sentence = "Dit is een zin van acht woorden lang."
        var book = TestEPUB()
        book.chapters = [
            Chapter(id: "c1", href: "een.xhtml", body: "<h2>Een</h2>" + String(repeating: "<p>\(sentence)</p>", count: 3)),
            Chapter(id: "c2", href: "twee.xhtml", body: "<h2>Twee</h2><p>\(sentence)</p>"),
        ]
        let pages = try pageTexts(book, wordsPerPage: 20)
        #expect(pages.count == 3)
        #expect(pages[0].hasPrefix("Een\n\n"))
        #expect(pages[2] == "Twee\n\n\(sentence)")
        #expect(pages.allSatisfy { ImportedDocument.wordCount($0) <= 20 })
    }

    @Test func skipsTheCoverTableOfContentsAndNavDocument() throws {
        var book = TestEPUB()
        book.chapters = [
            Chapter(id: "cover", href: "cover.xhtml", body: #"<div><img src="cover.jpg" alt="Omslag"/></div>"#),
            Chapter(id: "nav", href: "nav.xhtml", body: "<h1>Inhoud</h1><p>Hoofdstuk 1</p>", properties: "nav"),
            Chapter(id: "toc", href: "toc.xhtml", body: """
                <h1>Inhoud</h1>
                <p><a href="een.xhtml">Hoofdstuk een</a></p>
                <p><a href="twee.xhtml">Hoofdstuk twee</a></p>
                <p><a href="drie.xhtml">Hoofdstuk drie</a></p>
                """),
            Chapter(id: "c1", href: "een.xhtml", body: "<p>Het verhaal begint.</p>"),
        ]
        #expect(try pageTexts(book) == ["Het verhaal begint."])
    }

    @Test func keepsAChapterWithAFewLinks() throws {
        var book = TestEPUB()
        book.chapters = [Chapter(id: "c1", href: "een.xhtml", body: """
            <p>Zij liep naar de markt<a href="#n1">1</a> en kocht brood<a href="#n2">2</a> en kaas
            <a href="#n3">3</a> voor het hele gezin, want het was zaterdag en iedereen had honger.</p>
            """)]
        #expect(try pageTexts(book).count == 1)
    }

    @Test func fallsBackForDocumentsThatArentWellFormed() throws {
        var book = TestEPUB()
        let html = """
            <html><head><title>Oud</title><style>p {}</style></head>
            <body><h1>Hoofdstuk</h1><p>Eerste alinea met caf&eacute;<br>en meer.<p>Tweede <i>alinea</p>
            </body></html>
            """
        book.chapters = [Chapter(id: "c1", href: "oud.html", body: "", mediaType: "text/html",
                                 raw: Data(html.utf8))]
        #expect(try pageTexts(book) == ["Hoofdstuk\n\nEerste alinea met café en meer.\n\nTweede alinea"])
    }

    @Test func readsLatin1Documents() throws {
        var book = TestEPUB()
        let document = #"<?xml version="1.0" encoding="iso-8859-1"?><html><body><p>Één ruïne.</p></body></html>"#
        book.chapters = [Chapter(id: "c1", href: "een.xhtml", body: "",
                                 raw: document.data(using: .isoLatin1))]
        #expect(try pageTexts(book) == ["Één ruïne."])
    }

    @Test func dropsTheProjectGutenbergHeaderAndLicence() throws {
        var book = TestEPUB()
        book.chapters = [
            Chapter(id: "c0", href: "pg.xhtml", body: """
                <p>The Project Gutenberg eBook of De Avonden</p>
                <p>*** START OF THE PROJECT GUTENBERG EBOOK DE AVONDEN ***</p>
                <p>Het was nog donker.</p>
                """),
            Chapter(id: "c1", href: "een.xhtml", body: """
                <section class="pg-boilerplate pgheader" id="pg-header"><p>This eBook is for the use of anyone.</p></section>
                <p>Toen het licht werd.</p>
                <p>*** END OF THE PROJECT GUTENBERG EBOOK DE AVONDEN ***</p>
                <p>Updated editions will replace the previous one.</p>
                """),
            Chapter(id: "c2", href: "licentie.xhtml", body: "<p>THE FULL PROJECT GUTENBERG LICENSE</p>"),
        ]
        #expect(try pageTexts(book) == ["Het was nog donker.", "Toen het licht werd."])
    }

    @Test func refusesCopyProtectedBooks() throws {
        var book = TestEPUB()
        book.chapters = [Chapter(id: "c1", href: "een.xhtml", body: "<p>Geheim.</p>")]
        book.encryptionXML = """
            <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"
                        xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
              <enc:EncryptedData>
                <enc:EncryptionMethod Algorithm="http://www.w3.org/2001/04/xmlenc#aes128-cbc"/>
                <enc:CipherData><enc:CipherReference URI="OEBPS/een.xhtml"/></enc:CipherData>
              </enc:EncryptedData>
            </encryption>
            """
        #expect(throws: EPUBImporter.Message.drm) { try EPUBImporter.parse(book.data()) }
        #expect(EPUBImporter.Message.drm.message == "This book is copy-protected (DRM) and can't be imported.")
    }

    @Test func importsBooksWithObfuscatedFontsOnly() throws {
        var book = TestEPUB()
        book.chapters = [Chapter(id: "c1", href: "een.xhtml", body: "<p>Gewoon leesbaar.</p>")]
        book.extraFiles = ["OEBPS/fonts/letter.otf": Data([1, 2, 3])]
        book.encryptionXML = """
            <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"
                        xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
              <enc:EncryptedData>
                <enc:EncryptionMethod Algorithm="http://www.idpf.org/2008/embedding"/>
                <enc:CipherData><enc:CipherReference URI="OEBPS/fonts/letter.otf"/></enc:CipherData>
              </enc:EncryptedData>
            </encryption>
            """
        #expect(try pageTexts(book) == ["Gewoon leesbaar."])
    }

    @Test func rejectsFilesThatArentEPUBs() throws {
        #expect(throws: EPUBImporter.Message.notAnEPUB) { try EPUBImporter.parse(Data("Gewoon tekst.".utf8)) }
        #expect(throws: EPUBImporter.Message.notAnEPUB) { try EPUBImporter.parse(Data()) }

        var zip = TestZip()
        zip.add("foto.jpg", Data([0xFF, 0xD8, 0xFF]))
        #expect(throws: EPUBImporter.Message.notAnEPUB) { try EPUBImporter.parse(zip.data()) }
    }

    @Test func aBookWithoutTextThrows() throws {
        var book = TestEPUB()
        book.chapters = [Chapter(id: "cover", href: "cover.xhtml", body: #"<img src="cover.jpg" alt=""/>"#)]
        #expect(throws: EPUBImporter.Message.noText) { try EPUBImporter.parse(book.data()) }
    }

    @Test func capsTheNumberOfPages() throws {
        var book = TestEPUB()
        book.chapters = [Chapter(id: "c1", href: "een.xhtml",
                                 body: String(repeating: "<p>woord</p>", count: EPUBImporter.maxPages + 1))]
        #expect(throws: EPUBImporter.Message.tooManyPages) { try EPUBImporter.parse(book.data(), wordsPerPage: 1) }
    }

    @Test func damagedBooksThrowInsteadOfCrashing() throws {
        var book = TestEPUB()
        book.chapters = [Chapter(id: "c1", href: "een.xhtml", body: "<p>Een zin.</p>")]
        let data = book.data()
        for length in stride(from: 0, to: data.count, by: 7) {
            _ = try? EPUBImporter.parse(data.prefix(length))
        }
        for offset in data.indices {
            var corrupted = data
            corrupted[offset] ^= 0x5A
            _ = try? EPUBImporter.parse(corrupted)
        }
    }
}
