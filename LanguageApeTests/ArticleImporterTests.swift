import Foundation
import Synchronization
import Testing
@testable import LanguageApe

/// Importing a web article: Readability in an offscreen web view, the network layer (stubbed), and
/// parsing what the learner pasted. Nothing here touches the network.
struct ArticleImporterTests {
    private let base = URL(string: "https://nieuws.example.nl/artikel/2563412-kabinet-wil-meer-treinen")!

    // MARK: Extracting the article

    @Test func keepsOnlyTheArticleParagraphsInOrder() async throws {
        let document = try await ArticleImporter.document(fromHTML: Fixture.newsPage, baseURL: base)
        #expect(document.pages.count == 1)
        let paragraphs = try #require(document.pages.first?.text).components(separatedBy: "\n\n")
        #expect(paragraphs == Fixture.newsParagraphs)
    }

    @Test func leavesOutMenusSidebarsBannersCaptionsAndComments() async throws {
        let document = try await ArticleImporter.document(fromHTML: Fixture.newsPage, baseURL: base)
        let text = document.pages.compactMap(\.text).joined(separator: "\n\n")
        for clutter in ["Binnenland", "Meest gelezen", "cookies", "Akkoord", "Meer over dit onderwerp",
                        "Reacties", "Foto: ANP", "Utrecht Centraal", "Abonneer", "Privacy"] {
            #expect(!text.contains(clutter), "\(clutter) should have been left out")
        }
    }

    @Test func inlineTagsAndEntitiesStayInTheirParagraph() async throws {
        let document = try await ArticleImporter.document(fromHTML: Fixture.newsPage, baseURL: base)
        let text = try #require(document.pages.first?.text)
        #expect(text.contains("het plan niet alleen goed voor het klimaat"))   // <em>
        #expect(text.contains("vanmiddag in Den Haag. Een treinkaartje"))       // <a>
        #expect(text.contains("jongeren bovendien"))                            // &nbsp; is a plain space
        #expect(text.contains("café"))                                          // &eacute;
        #expect(!text.contains("\u{00A0}"))
    }

    @Test func titleComesFromThePageNotTheSiteName() async throws {
        let document = try await ArticleImporter.document(fromHTML: Fixture.newsPage, baseURL: base)
        #expect(document.title == "Kabinet wil meer treinen op drukke trajecten")
    }

    @Test func aLongArticleIsSplitIntoPages() async throws {
        let paragraphs = (1...30).map(Fixture.longParagraph)
        let document = try await ArticleImporter.document(fromHTML: Fixture.page(paragraphs: paragraphs),
                                                          baseURL: base)
        let pages = document.pages.compactMap(\.text)
        #expect(pages.count == document.pages.count)
        #expect(pages == ImportedDocument.paginate(paragraphs))
        #expect(pages.count > 3)
        #expect(pages.allSatisfy { ImportedDocument.wordCount($0) <= ImportedDocument.wordsPerPage })
    }

    @Test func aPageOfLinksIsNotAnArticle() async throws {
        await #expect(throws: ImportError("Couldn't find an article on that page.")) {
            try await ArticleImporter.document(fromHTML: Fixture.linkListPage, baseURL: base)
        }
    }

    @Test func anEmptyPageIsNotAnArticle() async throws {
        await #expect(throws: ImportError("Couldn't find an article on that page.")) {
            try await ArticleImporter.document(fromHTML: "<html><body><p>Hallo.</p></body></html>", baseURL: base)
        }
    }

    @Test func tooFewWordsIsNotAnArticle() {
        #expect(throws: ImportError("Couldn't find an article on that page.")) {
            try ArticleImporter.makeDocument(title: "Kort", paragraphs: ["Een paar woorden maar."])
        }
    }

    @Test func aShortStoryWinsOverLongerTeasersBesideIt() async throws {
        let document = try await ArticleImporter.document(fromHTML: Fixture.shortStoryPage, baseURL: base)
        #expect(document.title == "Niet goed beschermd tegen mazelen")
        #expect(document.pages == [.text(Fixture.shortStory)])
    }

    @Test func datelinesAndLeftoverControlsAreDropped() async throws {
        let page = Fixture.page(paragraphs: [Fixture.longParagraph(1), Fixture.longParagraph(2)])
            .replacingOccurrences(of: "<article>", with: """
                <article><div class="meta"><span>Redactie</span> · <time datetime="2026-12-03">3 december</time></div>
                <p>Bijgewerkt <time datetime="2026-12-03T13:20">vandaag, 13:20</time></p>
                """)
            .replacingOccurrences(of: "</article>", with: "<div>Uit</div></article>")
        let document = try await ArticleImporter.document(fromHTML: page, baseURL: base)
        #expect(document.pages == [.text(Fixture.longParagraph(1) + "\n\n" + Fixture.longParagraph(2))])
    }

    @Test func theSiteNameIsLeftOutOfTheTitle() {
        let host = "www.wablieft.be"
        #expect(ArticleImporter.storyTitle("Grijs Parijs | Wablieft", siteName: nil, host: host) == "Grijs Parijs")
        #expect(ArticleImporter.storyTitle("Treinen - NOS", siteName: nil, host: "nos.nl") == "Treinen")
        #expect(ArticleImporter.storyTitle("Treinen | nos.nl", siteName: nil, host: "nos.nl") == "Treinen")
        #expect(ArticleImporter.storyTitle("Treinen - Nostalgie", siteName: nil, host: "nos.nl") == "Treinen - Nostalgie")
        #expect(ArticleImporter.storyTitle("Treinen – De Krant", siteName: "De Krant", host: "x.nl") == "Treinen")
        #expect(ArticleImporter.storyTitle("Rutte - een portret", siteName: nil, host: host) == "Rutte - een portret")
        #expect(ArticleImporter.storyTitle("Grijs Parijs", siteName: nil, host: host) == "Grijs Parijs")
    }

    @Test func aHeadlineRepeatedInTheBodyIsDropped() throws {
        let body = Fixture.longParagraph(1)
        let document = try ArticleImporter.makeDocument(title: " Treinen ", paragraphs: ["Treinen", body])
        #expect(document == ImportedDocument(title: "Treinen", pages: [.text(body)]))
    }

    // MARK: Fetching (stubbed network)

    @Test func fetchesAndDecodesTheCharsetFromTheResponse() async throws {
        let url = URL(string: "https://latin1.example.nl/artikel")!
        let html = Fixture.page(paragraphs: [Fixture.longParagraph(1) + " Een café met crème."])
        StubURLProtocol.stub(url, body: try #require(html.data(using: .isoLatin1)),
                             headers: ["Content-Type": "text/html; charset=ISO-8859-1"])
        let document = try await ArticleImporter.document(from: url, session: StubURLProtocol.session)
        #expect(document.pages.first?.text?.hasSuffix("Een café met crème.") == true)
    }

    @Test func aSchemelessLinkIsFetchedOverHTTPS() async throws {
        let url = URL(string: "https://noscheme.example.nl/artikel/1")!
        StubURLProtocol.stub(url, body: Data(Fixture.newsPage.utf8), headers: ["Content-Type": "text/html"])
        let document = try await ArticleImporter.document(from: URL(string: "noscheme.example.nl/artikel/1")!,
                                                          session: StubURLProtocol.session)
        #expect(document.title == "Kabinet wil meer treinen op drukke trajecten")
    }

    @Test func aMissingPageCantBeLoaded() async throws {
        let url = URL(string: "https://missing.example.nl/weg")!
        StubURLProtocol.stub(url, status: 404, body: Data("<html>Niet gevonden</html>".utf8),
                             headers: ["Content-Type": "text/html"])
        await #expect(throws: ImportError("Couldn't load the page.")) {
            try await ArticleImporter.document(from: url, session: StubURLProtocol.session)
        }
    }

    @Test func aPDFIsNotAWebPage() async throws {
        let url = URL(string: "https://pdf.example.nl/folder.pdf")!
        StubURLProtocol.stub(url, body: Data("%PDF-1.7".utf8), headers: ["Content-Type": "application/pdf"])
        await #expect(throws: ImportError("That link isn't a web page.")) {
            try await ArticleImporter.document(from: url, session: StubURLProtocol.session)
        }
    }

    @Test func beingOfflineSaysSo() async throws {
        let url = URL(string: "https://offline.example.nl/artikel")!
        StubURLProtocol.stub(url, error: URLError(.notConnectedToInternet))
        await #expect(throws: ImportError("No internet connection.")) {
            try await ArticleImporter.document(from: url, session: StubURLProtocol.session)
        }
    }

    @Test func otherSchemesAreNotWebPages() async {
        await #expect(throws: ImportError("That link isn't a web page.")) {
            try await ArticleImporter.document(from: URL(string: "mailto:redactie@example.nl")!,
                                               session: StubURLProtocol.session)
        }
    }

    // MARK: Decoding

    @Test func decodingUsesTheMetaCharsetWhenTheServerSendsNone() {
        let html = #"<html><head><meta charset="windows-1252"></head><body>Één café</body></html>"#
        let data = html.data(using: .windowsCP1252)!
        #expect(ArticleImporter.decode(data, textEncodingName: nil)?.contains("Één café") == true)
    }

    @Test func decodingReadsTheHTTPEquivMetaTag() {
        let html = #"<meta http-equiv="Content-Type" content="text/html; charset=iso-8859-1"><p>crème</p>"#
        #expect(ArticleImporter.declaredCharset(in: Data(html.utf8))?.lowercased() == "iso-8859-1")
        #expect(ArticleImporter.decode(html.data(using: .isoLatin1)!, textEncodingName: nil)?.contains("crème") == true)
    }

    @Test func decodingDefaultsToUTF8() {
        #expect(ArticleImporter.decode(Data("<p>café</p>".utf8), textEncodingName: nil) == "<p>café</p>")
        #expect(ArticleImporter.decode(Data([0xEF, 0xBB, 0xBF] + Array("<p>één</p>".utf8)),
                                       textEncodingName: "iso-8859-1") == "<p>één</p>")
    }

    @Test func htmlIsRecognisedByTypeOrContent() {
        #expect(ArticleImporter.isHTML(mimeType: "text/html", data: Data()))
        #expect(ArticleImporter.isHTML(mimeType: "application/xhtml+xml", data: Data()))
        #expect(!ArticleImporter.isHTML(mimeType: "image/jpeg", data: Data()))
        #expect(ArticleImporter.isHTML(mimeType: nil, data: Data("<!DOCTYPE html><html>".utf8)))
        #expect(!ArticleImporter.isHTML(mimeType: nil, data: Data("%PDF-1.7".utf8)))
    }

    // MARK: Parsing what the learner pasted

    @Test(arguments: [
        ("https://nos.nl/artikel/2563412-kabinet", "https://nos.nl/artikel/2563412-kabinet"),
        ("nos.nl/artikel/2563412-kabinet", "https://nos.nl/artikel/2563412-kabinet"),
        ("  https://www.wablieft.be/nl/nieuws/x \n", "https://www.wablieft.be/nl/nieuws/x"),
        ("\twww.wablieft.be/nl\n", "https://www.wablieft.be/nl"),
        ("http://example.nl/a?b=c#d", "http://example.nl/a?b=c#d"),
        ("HTTPS://NOS.NL/", "HTTPS://NOS.NL/"),
        ("<https://nos.nl/artikel/1>", "https://nos.nl/artikel/1"),
        ("\"nos.nl/artikel/1\"", "https://nos.nl/artikel/1"),
        ("nos.nl:443/artikel", "https://nos.nl:443/artikel"),
        ("Lees dit: https://nos.nl/artikel/1.", "https://nos.nl/artikel/1"),
    ])
    func pastedLinks(_ pasted: String, _ expected: String) {
        #expect(ArticleImporter.url(from: pasted)?.absoluteString == expected)
    }

    @Test(arguments: [
        "", "   ", "hallo", "hallo wereld", "Het kabinet wil meer treinen.", "12.5",
        "mailto:redactie@nos.nl", "tel:0612345678", "ftp://example.nl/bestand", "javascript:alert(1)",
        "file:///Users/ik/artikel.html", "https://", "https://localhost/test",
    ])
    func notLinks(_ pasted: String) {
        #expect(ArticleImporter.url(from: pasted) == nil)
    }
}

// MARK: - Fixtures

private enum Fixture {
    /// The article's paragraphs as the learner should get them.
    static let newsParagraphs = [
        "Het kabinet wil dat meer mensen in Nederland de trein nemen in plaats van de auto. Daarom komen er de komende jaren extra treinen op drukke trajecten, zoals tussen Utrecht en Amsterdam.",
        "Volgens de minister is het plan niet alleen goed voor het klimaat. \"Ook reizigers zelf hebben er baat bij\", zei ze vanmiddag in Den Haag. Een treinkaartje wordt voor jongeren bovendien goedkoper.",
        "Wat verandert er voor reizigers?",
        "Vanaf volgend jaar rijden er op zaterdag en zondag meer intercity's. Ook komen er nieuwe nachttreinen naar Brussel en Keulen. De vervoerder verwacht dat het café in de trein dan ook langer open blijft.",
        "Niet iedereen is blij met de plannen. De reizigersvereniging vindt dat het kabinet eerst de vertragingen moet aanpakken. \"Een extra trein heeft geen zin als hij te laat komt\", zegt een woordvoerder.",
        "De Tweede Kamer praat volgende week over het plan. Een meerderheid lijkt voor te stemmen, maar de oppositie wil eerst weten hoeveel het gaat kosten.",
    ]

    /// A news page with everything around the article that a reader doesn't want.
    static let newsPage = #"""
    <!DOCTYPE html>
    <html lang="nl">
    <head>
      <meta charset="utf-8">
      <title>Kabinet wil meer treinen op drukke trajecten | Nieuwsdienst</title>
      <meta property="og:title" content="Kabinet wil meer treinen op drukke trajecten">
      <meta property="og:site_name" content="Nieuwsdienst">
      <link rel="stylesheet" href="/static/site.css">
      <script src="https://tracker.example.com/t.js"></script>
      <script>window.dataLayer = []; document.write("<p>Script-tekst die er niet in hoort.</p>");</script>
    </head>
    <body>
      <div id="cookie-banner" class="cookie-banner">
        <p>Wij gebruiken cookies om de site te verbeteren en advertenties te tonen. Klik op akkoord om verder te gaan, of pas je voorkeuren aan.</p>
        <button>Akkoord</button>
      </div>
      <header class="site-header">
        <a href="/" class="logo"><img src="/logo.svg" alt="Nieuwsdienst"></a>
        <nav class="menu">
          <ul>
            <li><a href="/binnenland">Binnenland</a></li>
            <li><a href="/buitenland">Buitenland</a></li>
            <li><a href="/politiek">Politiek</a></li>
            <li><a href="/economie">Economie</a></li>
            <li><a href="/sport">Sport</a></li>
          </ul>
        </nav>
      </header>
      <main>
        <article class="article">
          <h1>Kabinet wil meer treinen op drukke trajecten</h1>
          <p class="byline">Door onze redactie &middot; 3 december 2026, 14:02</p>
          <figure class="article-image">
            <img src="/images/intercity.jpg" alt="Een intercity">
            <figcaption>Een intercity op station Utrecht Centraal <span class="credit">Foto: ANP</span></figcaption>
          </figure>
          <p>Het kabinet wil dat meer mensen in Nederland de trein nemen in plaats van de auto. Daarom komen er de komende jaren extra treinen op drukke trajecten, zoals tussen Utrecht en Amsterdam.</p>
          <p>Volgens de minister is het plan <em>niet</em> alleen goed voor het klimaat. "Ook reizigers zelf hebben er baat bij", zei ze vanmiddag in <a href="/tag/den-haag">Den Haag</a>. Een treinkaartje wordt voor jongeren&nbsp;bovendien goedkoper.</p>
          <h2>Wat verandert er voor reizigers?</h2>
          <p>Vanaf volgend jaar rijden er op zaterdag en zondag meer intercity's. Ook komen er nieuwe nachttreinen naar Brussel en Keulen. De vervoerder verwacht dat het caf&eacute; in de trein dan ook langer open blijft.</p>
          <p>Niet iedereen is blij met de plannen. De reizigersvereniging vindt dat het kabinet eerst de vertragingen moet aanpakken. "Een extra trein heeft geen zin als hij te laat komt", zegt een woordvoerder.</p>
          <p>De Tweede Kamer praat volgende week over het plan. Een meerderheid lijkt voor te stemmen, maar de oppositie wil eerst weten hoeveel het gaat kosten.</p>
        </article>
        <section class="related">
          <h2>Meer over dit onderwerp</h2>
          <ul>
            <li><a href="/artikel/1">Treinkaartje volgend jaar weer duurder</a></li>
            <li><a href="/artikel/2">Storing legt treinverkeer rond Utrecht stil</a></li>
            <li><a href="/artikel/3">Nachttrein naar Wenen rijdt vaker</a></li>
          </ul>
        </section>
        <section id="comments" class="comments">
          <h2>Reacties</h2>
          <div class="comment"><p>Eindelijk! Ik sta elke ochtend in een overvolle trein, dus dit is goed nieuws voor iedereen.</p></div>
          <div class="comment"><p>Eerst zien, dan geloven. Het kabinet belooft dit al jaren en er verandert nooit iets.</p></div>
        </section>
      </main>
      <aside class="sidebar">
        <h3>Meest gelezen</h3>
        <ol>
          <li><a href="/artikel/4">Weerbericht: het wordt een koude week</a></li>
          <li><a href="/artikel/5">Nieuwe regels voor elektrische fietsen</a></li>
          <li><a href="/artikel/6">Museum krijgt schilderij terug na veertig jaar</a></li>
        </ol>
        <div class="newsletter"><p>Abonneer je op onze nieuwsbrief en mis nooit meer het belangrijkste nieuws.</p></div>
      </aside>
      <footer class="site-footer">
        <a href="/privacy">Privacy</a> · <a href="/contact">Contact</a> · © 2026 Nieuwsdienst
      </footer>
    </body>
    </html>
    """#

    /// A homepage: headlines and menus, no article.
    static let linkListPage: String = {
        let headlines = [
            "Kabinet wil meer treinen op drukke trajecten", "Storing legt treinverkeer rond Utrecht stil",
            "Weerbericht: het wordt een koude week", "Nieuwe regels voor elektrische fietsen",
            "Museum krijgt schilderij terug na veertig jaar", "Boeren protesteren opnieuw in Den Haag",
            "Huizenprijzen stijgen minder hard dan verwacht", "Voetbalclub ontslaat trainer na nederlaag",
            "Gemeente plant duizend nieuwe bomen in de stad", "Minder mensen roken dan tien jaar geleden",
            "Schoolkinderen krijgen gratis ontbijt op school", "Brand in fabriek bij Rotterdam is onder controle",
        ]
        let items = headlines.enumerated()
            .map { #"<li class="teaser"><a href="/artikel/\#($0.offset)"><h3>\#($0.element)</h3><span>Lees meer</span></a></li>"# }
            .joined(separator: "\n")
        return #"""
        <!DOCTYPE html>
        <html lang="nl"><head><meta charset="utf-8"><title>Nieuwsdienst - het laatste nieuws</title></head>
        <body>
          <nav><a href="/">Home</a> <a href="/binnenland">Binnenland</a> <a href="/buitenland">Buitenland</a></nav>
          <main><h2>Het laatste nieuws</h2><ul class="teasers">\#(items)</ul></main>
          <footer><a href="/privacy">Privacy</a> <a href="/contact">Contact</a></footer>
        </body></html>
        """#
    }()

    static let shortStory = "Te weinig Belgische kinderen zijn goed beschermd tegen de ziekte mazelen. In 2025 kreeg 73 % de twee nodige vaccins. Dat zou 95 % moeten zijn. Met twee vaccins zijn de kinderen goed beschermd. En het virus kan zich moeilijker verspreiden. De ziekte is heel besmettelijk. De vaccins zijn gratis."

    /// A short easy-reading story with longer teasers for other stories under it, marked up like a
    /// Drupal site (whose "field--label-hidden" classes Readability scores down).
    static let shortStoryPage: String = {
        let teaser = """
            <div class="views-row"><article class="node node--view-mode-teaser"><a href="/nl/krant/x" rel="bookmark">
            <div class="node__content"><p>binnenland</p><h3><span>Het grootste drama uit de sport</span></h3>
            <p><span>In de filmzaal kan je nu naar een film over het drama, die vertelt het verhaal van een groot drama in het voetbal, dat gebeurde op 29 mei 1985. In het stadion in Brussel vielen toen 39 doden, en het is de grootste ramp ooit bij een sportwedstrijd in België. Hoe kon die ramp gebeuren, en wie was er schuldig?</span></p>
            </div></a></article></div>
            """
        return """
            <!DOCTYPE html><html lang="nl"><head><meta charset="utf-8">
            <title>Niet goed beschermd tegen mazelen | Wablieft</title></head>
            <body><nav><a href="/nl/krant">overzicht</a> <a href="/nl/krant/binnenland">België</a></nav>
            <div class="newspaper-container"><article class="node node--type-newspaper-article node--view-mode-full">
              <h1 class="page-title"><span class="field field--name-title field--label-hidden">Niet goed beschermd tegen mazelen</span></h1>
              <div class="node__content">
                <div class="npa-info"><span class="npa-category">binnenland</span> - 01 12 2026</div>
                <div class="field field--name-field-credit field--label-hidden field__item">AFP / R. Schemidt</div>
                <div class="rs_skip rsbtn"><a href="//voorlezen.example.com/play"><span>Lees voor</span></a></div>
                <div class="field field--name-field-blocks field--label-hidden field__items"><div class="field__item">
                  <div class="clearfix text-formatted field field--name-field-text field--label-hidden field__item"><p dir="ltr"><span>\(shortStory)</span></p></div>
                  <div class="field field--name-field-grey-background field--label-hidden field__item">Uit</div>
                </div></div>
              </div>
            </article>
            <aside><p class="share-title">Deel</p></aside></div>
            <h2>Gerelateerd</h2>\(teaser)\(teaser.replacingOccurrences(of: "/x", with: "/y"))
            </body></html>
            """
    }()

    static func longParagraph(_ number: Int) -> String {
        "Dit is alinea \(number) van een lang verhaal over een kleine stad aan de rivier. In de zomer komen er veel toeristen, die op terrasjes zitten, over de oude brug lopen en ijs eten bij de bakker. In de winter is het er stil, en dan kennen de mensen elkaar weer bij naam."
    }

    /// A plain article page around the given paragraphs.
    static func page(paragraphs: [String]) -> String {
        let body = paragraphs.map { "<p>\($0)</p>" }.joined(separator: "\n")
        return """
        <!DOCTYPE html>
        <html lang="nl"><head><title>Een stad aan de rivier</title></head>
        <body><nav><a href="/">Home</a> <a href="/verhalen">Verhalen</a></nav>
        <article>\(body)</article>
        <footer><a href="/contact">Contact</a></footer></body></html>
        """
    }
}

// MARK: - Network stub

/// Answers requests from a table instead of the network.
private nonisolated final class StubURLProtocol: URLProtocol {
    private enum Answer {
        case response(status: Int, headers: [String: String], body: Data)
        case failure(URLError)
    }

    private static let answers = Mutex<[String: Answer]>([:])

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }()

    static func stub(_ url: URL, status: Int = 200, body: Data, headers: [String: String]) {
        answers.withLock { $0[url.absoluteString] = .response(status: status, headers: headers, body: body) }
    }

    static func stub(_ url: URL, error: URLError) {
        answers.withLock { $0[url.absoluteString] = .failure(error) }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let answer = Self.answers.withLock({ $0[url.absoluteString] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        switch answer {
        case .response(let status, let headers, let body):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
