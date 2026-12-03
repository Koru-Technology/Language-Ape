import Foundation
import WebKit

/// Imports a web article (a news story, a blog post) from a link: fetches the page, keeps only the
/// article's text with Mozilla's Readability (`Resources/Readability`, the engine behind Firefox
/// Reader View) and splits it into reader pages.
///
/// Readability runs in an offscreen `WKWebView`, but the page itself is never loaded there: the HTML
/// is parsed with `DOMParser`, which builds a document without running the page's scripts or
/// fetching its images, styles, frames or trackers. So apart from the one request for the HTML,
/// importing an article touches no network.
enum ArticleImporter {
    /// The fewest words an article must have; anything shorter is a menu, a teaser or an error page.
    nonisolated static let minimumWords = 50

    /// Import the article at `url`. Accepts a link without a scheme ("nos.nl/artikel/…"), which is
    /// fetched over https. Throws an `ImportError` with a message for the learner.
    static func document(from url: URL) async throws -> ImportedDocument {
        try await document(from: url, session: session)
    }

    /// `document(from:)` with a given session (tests stub the network).
    static func document(from url: URL, session: URLSession) async throws -> ImportedDocument {
        guard let webURL = webURL(url) else { throw ImportError(Message.notAWebPage) }
        let page = try await fetch(webURL, session: session)
        return try await document(fromHTML: page.html, baseURL: page.url)
    }

    /// The article in an already-downloaded page. `baseURL` is the page's address.
    static func document(fromHTML html: String, baseURL: URL) async throws -> ImportedDocument {
        let article = try await extract(html: html, baseURL: baseURL)
        let title = (article.title ?? article.pageTitle).map {
            storyTitle($0, siteName: article.siteName, host: baseURL.host())
        }
        return try makeDocument(title: title, paragraphs: article.paragraphs)
    }

    /// The web link in what the learner pasted, or nil if it isn't one. Surrounding whitespace and
    /// quotes are ignored, a missing scheme means https, and a sentence with a link in it ("Lees dit:
    /// https://…") gives that link. Other schemes (`mailto:`, `ftp:`) and plain words are not links.
    nonisolated static func url(from text: String) -> URL? {
        let quotes = CharacterSet(charactersIn: "<>\"'“”‘’")
        var candidate = text.trimmingCharacters(in: .whitespacesAndNewlines.union(quotes))
        if candidate.contains(where: \.isWhitespace) {
            guard let word = candidate.split(whereSeparator: \.isWhitespace).first(where: {
                let lowered = $0.lowercased()
                return lowered.hasPrefix("http://") || lowered.hasPrefix("https://")
            }) else { return nil }
            candidate = String(word).trimmingCharacters(in: quotes.union(CharacterSet(charactersIn: ".,;:!?")))
        }
        guard !candidate.isEmpty else { return nil }

        let lowered = candidate.lowercased()
        if !(lowered.hasPrefix("http://") || lowered.hasPrefix("https://")) {
            // Another scheme isn't a web page; "host:port" (a colon followed by digits) is fine.
            if candidate.range(of: #"^[A-Za-z][A-Za-z0-9+.\-]*:(?!\d)"#, options: .regularExpression) != nil {
                return nil
            }
            candidate = (candidate.hasPrefix("//") ? "https:" : "https://") + candidate
        }
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host(percentEncoded: false), isPlausibleHost(host) else { return nil }
        return url
    }

    // MARK: - Learner-facing messages

    nonisolated enum Message {
        static let couldNotLoad = "Couldn't load the page."
        static let notAWebPage = "That link isn't a web page."
        static let offline = "No internet connection."
        static let timedOut = "The page took too long to load."
        static let unknownSite = "Couldn't find that website. Check the link."
        static let noArticle = "Couldn't find an article on that page."
    }

    // MARK: - Fetching

    nonisolated struct FetchedPage: Sendable {
        var html: String
        /// Where the page ended up after redirects.
        var url: URL
    }

    /// A Safari user agent with nothing about the device or the learner in it. Some news sites send
    /// a stripped-down page, or none, to clients they don't recognise.
    nonisolated static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    /// No cookies or cache kept between imports.
    nonisolated static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 40
        return URLSession(configuration: configuration)
    }()

    /// The URL to fetch: an http(s) link as is, a scheme-less one as https, anything else nil.
    nonisolated static func webURL(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased() else { return self.url(from: url.absoluteString) }
        guard scheme == "http" || scheme == "https", let host = url.host(), !host.isEmpty else { return nil }
        return url
    }

    /// Download the page's HTML (following redirects) and decode it with its declared charset.
    @concurrent
    nonisolated static func fetch(_ url: URL, session: URLSession) async throws -> FetchedPage {
        // App Transport Security blocks plain http, and nearly every site serves https anyway.
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if components?.scheme?.lowercased() == "http" { components?.scheme = "https" }
        var request = URLRequest(url: components?.url ?? url, timeoutInterval: 20)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("nl-NL,nl;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled, Task.isCancelled { throw CancellationError() }
            throw ImportError(message(for: error))
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ImportError(Message.couldNotLoad)
        }
        guard isHTML(mimeType: http.mimeType, data: data) else { throw ImportError(Message.notAWebPage) }
        guard let html = decode(data, textEncodingName: http.textEncodingName) else {
            throw ImportError(Message.couldNotLoad)
        }
        return FetchedPage(html: html, url: http.url ?? request.url ?? url)
    }

    nonisolated static func message(for error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            Message.offline
        case .timedOut:
            Message.timedOut
        case .cannotFindHost, .dnsLookupFailed:
            Message.unknownSite
        default:
            Message.couldNotLoad
        }
    }

    /// HTML or XHTML by its content type, or, when the server sent none, by its first bytes.
    nonisolated static func isHTML(mimeType: String?, data: Data) -> Bool {
        if let mimeType = mimeType?.lowercased(), mimeType != "application/octet-stream" {
            return mimeType == "text/html" || mimeType == "application/xhtml+xml"
        }
        let start = String(decoding: data.prefix(1024), as: UTF8.self).lowercased()
        return start.contains("<!doctype html") || start.contains("<html")
    }

    /// Decode a page: a byte-order mark wins, then the charset from the response, then the one in a
    /// `<meta>` tag, then UTF-8. Like browsers, ISO-8859-1 and ASCII are read as Windows-1252.
    nonisolated static func decode(_ data: Data, textEncodingName: String?) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        for name in [textEncodingName, declaredCharset(in: data)].compactMap({ $0 }) {
            if let encoding = encoding(named: name), let text = String(data: data, encoding: encoding) {
                return text
            }
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
    }

    /// The charset of a `<meta charset>` or `<meta http-equiv="Content-Type">` tag near the top.
    nonisolated static func declaredCharset(in data: Data) -> String? {
        let head = String(decoding: data.prefix(4096), as: UTF8.self)
        guard let match = head.range(of: #"<meta[^>]+charset\s*=\s*["']?\s*[A-Za-z0-9._:\-]+"#,
                                     options: [.regularExpression, .caseInsensitive]) else { return nil }
        let tag = head[match]
        guard let equals = tag.range(of: "charset", options: .caseInsensitive) else { return nil }
        let value = tag[equals.upperBound...].drop { $0 == "=" || $0 == "\"" || $0 == "'" || $0.isWhitespace }
        return value.isEmpty ? nil : String(value)
    }

    nonisolated static func encoding(named name: String) -> String.Encoding? {
        let cfEncoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        guard cfEncoding != kCFStringEncodingInvalidId else { return nil }
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
        return encoding == .isoLatin1 || encoding == .ascii ? .windowsCP1252 : encoding
    }

    // MARK: - Building the document

    /// The title without the site's name: "Grijs Parijs | Wablieft" → "Grijs Parijs". Readability
    /// already does this for long titles, but keeps the name when the rest is only a word or two.
    nonisolated static func storyTitle(_ title: String, siteName: String?, host: String?) -> String {
        var names = host?.split(separator: ".").map(String.init) ?? []
        if let siteName { names.append(siteName) }
        names = names.map { $0.lowercased().filter { !$0.isWhitespace } }
            .filter { $0.count >= 3 && !["www", "com", "org", "net"].contains($0) }
        for separator in [" | ", " - ", " – ", " — ", " · ", " :: "] {
            guard let range = title.range(of: separator, options: .backwards) else { continue }
            let suffix = title[range.upperBound...].lowercased().filter { !$0.isWhitespace }
            let rest = title[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty, names.contains(where: { suffix == $0 || suffix.hasPrefix($0 + ".") }) {
                return rest
            }
        }
        return title
    }

    /// Turn the article's paragraphs into reader pages, or throw if there's too little to read.
    nonisolated static func makeDocument(title: String?, paragraphs: [String]) throws -> ImportedDocument {
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        var paragraphs = paragraphs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        // The headline sometimes survives in the body as well; it's the story's title already.
        if let title, let first = paragraphs.first, first.caseInsensitiveCompare(title) == .orderedSame {
            paragraphs.removeFirst()
        }
        // A word or two left over from the page's controls ("Uit", "Deel") after the last sentence.
        while let last = paragraphs.last, ImportedDocument.wordCount(last) <= 2,
              last.last.map({ !".!?…\"”’)".contains($0) }) ?? false {
            paragraphs.removeLast()
        }
        guard paragraphs.map(ImportedDocument.wordCount).reduce(0, +) >= minimumWords else {
            throw ImportError(Message.noArticle)
        }
        return ImportedDocument(title: title?.isEmpty == false ? title : nil,
                                pages: ImportedDocument.paginate(paragraphs).map(ImportedPage.text))
    }

    // MARK: - Readability

    private struct ExtractedArticle: Decodable {
        /// Readability's title (Open Graph, JSON-LD or a cleaned-up `<title>`).
        var title: String?
        /// The page's `<title>`, as a fallback.
        var pageTitle: String?
        var siteName: String?
        var paragraphs: [String]
    }

    /// How long Readability may take. A big page takes well under a second.
    private static let scriptDeadline = Duration.seconds(15)

    private static let readabilitySource: String? = Bundle.main
        .url(forResource: "Readability", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    /// Run Readability on the HTML in a throwaway, offscreen web view and read back the paragraphs.
    private static func extract(html: String, baseURL: URL) async throws -> ExtractedArticle {
        guard let readabilitySource else { throw ImportError(Message.noArticle) }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // Belt and braces: nothing is loaded into the view, and if it were, its scripts wouldn't run.
        // Our own script still runs (in its own content world).
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        defer { webView.stopLoading() }

        let script = readabilitySource + "\n" + extractionScript
        let arguments: [String: Any] = ["html": html, "baseURL": baseURL.absoluteString, "minimumWords": minimumWords]
        let pending = PendingScript()
        // The completion-handler form, not the async one: if the web content process can't start (a
        // sandboxed build without the network-client entitlement) WebKit never answers, and the
        // deadline below has to be able to end the wait.
        let json: String = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending.continuation = continuation
                webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .defaultClient) { result in
                    switch result {
                    case .success(let value as String): pending.finish(with: .success(value))
                    default: pending.finish(with: .failure(ImportError(Message.noArticle)))
                    }
                }
                pending.deadline = Task {
                    try await Task.sleep(for: scriptDeadline)
                    pending.finish(with: .failure(ImportError(Message.noArticle)))
                }
            }
        } onCancel: {
            Task { @MainActor in pending.finish(with: .failure(CancellationError())) }
        }
        guard let article = try? JSONDecoder().decode(ExtractedArticle.self, from: Data(json.utf8)) else {
            throw ImportError(Message.noArticle)
        }
        return article
    }

    /// Runs after Readability.js's source, with `html`, `baseURL` and `minimumWords` as arguments.
    /// Returns JSON: `{ title, pageTitle, paragraphs }`. Each block element (paragraph, heading, list
    /// item, quote) becomes one paragraph; inline tags don't break one. Figures, captions, photo
    /// credits, bylines and datelines, tables and footnote markers are skipped, as are blocks that
    /// are all link text (leftover "read more" lists).
    private static let extractionScript = #"""
    const blocks = new Set(["ADDRESS", "ARTICLE", "ASIDE", "BLOCKQUOTE", "CAPTION", "DD", "DETAILS", "DIV",
      "DL", "DT", "FOOTER", "H1", "H2", "H3", "H4", "H5", "H6", "HEADER", "HR", "LI", "MAIN", "NAV", "OL",
      "P", "PRE", "SECTION", "SUMMARY", "UL"]);
    // Tables too: fact boxes and data tables fall apart into one-word paragraphs.
    const skipped = new Set(["AUDIO", "BUTTON", "CANVAS", "EMBED", "FIGCAPTION", "FIGURE", "FORM", "IFRAME",
      "IMG", "INPUT", "MATH", "NOSCRIPT", "OBJECT", "PICTURE", "SCRIPT", "SELECT", "STYLE", "SVG", "TABLE",
      "TEMPLATE", "TEXTAREA", "VIDEO"]);
    // Class names of captions, photo credits and "NOS Nieuws • vandaag, 11:29" lines, also inside
    // generated names like "AW3SQa_metaData".
    const clutterClass = /(^|[\s_-])(caption|credits?|copyright|byline|dateline|meta|metadata)([\s_-]|$)/i;
    const invisible = /[\u00AD\u200B\u200C\u200D\u2060\uFEFF]/g;
    const visibleLength = (string) => string.replace(invisible, "").replace(/\s+/g, "").length;
    const wordCount = (strings) => strings.join(" ").split(/\s+/).filter(Boolean).length;
    // Short, so that a container that happens to have such a class keeps its article.
    const isClutter = (element) =>
      clutterClass.test(element.getAttribute("class") || "") && wordCount([element.textContent]) < 30;

    function paragraphsIn(root) {
      const paragraphs = [];
      let text = "";
      let linkCharacters = 0;
      let hasTime = false;

      function flush() {
        const paragraph = text.replace(invisible, "").replace(/\s+/g, " ").trim();
        const allLinks = linkCharacters >= visibleLength(paragraph) * 0.9;
        const dateline = hasTime && wordCount([paragraph]) < 12;
        text = "";
        linkCharacters = 0;
        hasTime = false;
        if (paragraph && !allLinks && !dateline) paragraphs.push(paragraph);
      }

      function walk(node, inLink) {
        for (const child of node.childNodes) {
          if (child.nodeType === Node.TEXT_NODE) {
            text += child.data;
            if (inLink) linkCharacters += visibleLength(child.data);
            continue;
          }
          if (child.nodeType !== Node.ELEMENT_NODE) continue;
          const tag = child.tagName.toUpperCase();
          if (skipped.has(tag) || child.hidden || child.getAttribute("aria-hidden") === "true") continue;
          if (isClutter(child)) continue;
          if (tag === "SUP" && /^\s*\[?\s*\d+\s*\]?\s*$/.test(child.textContent)) continue;
          if (tag === "BR") { flush(); continue; }
          if (tag === "TIME") hasTime = true;
          const link = inLink || tag === "A";
          if (blocks.has(tag)) {
            flush();
            walk(child, link);
            flush();
          } else {
            walk(child, link);
          }
        }
      }

      walk(root, false);
      flush();
      return paragraphs;
    }

    function readable(document) {
      // Before Readability, which turns some <div>s into <p>s without their classes.
      for (const element of Array.from(document.querySelectorAll("[class]"))) {
        if (element.isConnected && isClutter(element)) element.remove();
      }
      const article = new Readability(document, { keepClasses: true, serializer: (element) => element }).parse();
      if (!article || !article.content) return null;
      return {
        title: (article.title || "").trim() || null,
        siteName: (article.siteName || "").trim() || null,
        paragraphs: paragraphsIn(article.content),
      };
    }

    const doc = new DOMParser().parseFromString(html, "text/html");
    if (doc.head && !doc.querySelector("base[href]")) {
      const base = doc.createElement("base");
      base.setAttribute("href", baseURL);
      doc.head.prepend(base);
    }
    const pageTitle = (doc.title || "").trim() || null;

    // Readability scores the whole page and can pick a long teaser beside a short story. When the
    // page marks its story as the one innermost <article> holding the headline, read that first.
    let result = null;
    const scoped = doc.cloneNode(true);
    const withHeadline = Array.from(scoped.querySelectorAll("article")).filter((a) => a.querySelector("h1"));
    const stories = withHeadline.filter((a) => !withHeadline.some((b) => b !== a && a.contains(b)));
    if (stories.length === 1 && scoped.body) {
      scoped.body.replaceChildren(stories[0]);
      result = readable(scoped);
    }
    if (!result || wordCount(result.paragraphs) < minimumWords) {
      result = readable(doc) || result;
    }
    return JSON.stringify(Object.assign({ title: null, siteName: null, paragraphs: [] }, result, { pageTitle }));
    """#
}

/// One script run's continuation, resumed exactly once: by WebKit, the deadline or cancellation.
private final class PendingScript {
    var continuation: CheckedContinuation<String, any Error>?
    var deadline: Task<Void, any Error>?

    func finish(with result: Result<String, any Error>) {
        continuation?.resume(with: result)
        continuation = nil
        deadline?.cancel()
        deadline = nil
    }
}

private extension ArticleImporter {
    /// A public host name or IPv4 address: "nos.nl", "www.wablieft.be", "192.168.1.1"; not "hallo".
    nonisolated static func isPlausibleHost(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }),
              labels.allSatisfy({ $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }) else { return false }
        if labels.allSatisfy({ $0.allSatisfy(\.isNumber) }) {
            return labels.count == 4 && labels.allSatisfy { (Int($0) ?? 256) < 256 }
        }
        guard let topLevel = labels.last else { return false }
        return topLevel.count >= 2 && !topLevel.allSatisfy(\.isNumber)
    }
}
