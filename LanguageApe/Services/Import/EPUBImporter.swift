import Foundation

/// Turns an EPUB book into reader pages: the spine's documents in reading order, each chapter
/// starting on a new page, paragraphs grouped into pages of about `ImportedDocument.wordsPerPage` words.
nonisolated enum EPUBImporter {
    /// Imports stop here rather than making a library entry nobody can page through.
    static let maxPages = 2_000

    /// Throws `ImportError` with a learner-facing message (not an EPUB, DRM-protected, no text).
    @concurrent static func document(from data: Data) async throws -> ImportedDocument {
        try parse(data)
    }

    static func parse(_ data: Data, wordsPerPage: Int = ImportedDocument.wordsPerPage) throws -> ImportedDocument {
        let archive: ZipArchive
        do {
            archive = try ZipArchive(data: data)
        } catch let failure as ZipArchive.Failure {
            throw importError(for: failure)
        }

        let encrypted = encryptedPaths(in: archive)
        if encrypted.contains(where: isContentPath) { throw Message.drm }

        guard let opfPath = rootfilePath(in: archive),
              let opfData = try read(opfPath, from: archive),
              let package = Package(opfData) else {
            throw Message.notAnEPUB
        }
        let base = directory(of: opfPath)

        var chapters: [[String]] = []
        for itemref in package.spine where itemref.isLinear {
            try Task.checkCancellation()
            guard let item = package.manifest[itemref.idref], !item.properties.contains("nav") else { continue }
            let path = resolve(item.href, relativeTo: base)
            guard isHTML(mediaType: item.mediaType, path: path) else { continue }
            if encrypted.contains(path) { throw Message.drm }
            guard let document = try read(path, from: archive) else { continue }   // missing: skip it
            let text = XHTMLText(document)
            if text.isMostlyLinks { continue }   // a table of contents
            chapters.append(text.paragraphs)
        }
        chapters = removingGutenbergBoilerplate(chapters)

        var pages: [ImportedPage] = []
        for chapter in chapters {
            pages += ImportedDocument.paginate(chapter, wordsPerPage: wordsPerPage).map(ImportedPage.text)
            if pages.count > maxPages { throw Message.tooManyPages }
        }
        guard !pages.isEmpty else { throw Message.noText }
        return ImportedDocument(title: package.title, pages: pages)
    }

    // MARK: - Messages

    nonisolated enum Message {
        static let notAnEPUB = ImportError("This file isn't an EPUB book, or it's damaged.")
        static let drm = ImportError("This book is copy-protected (DRM) and can't be imported.")
        static let noText = ImportError("This book doesn't contain any text to import.")
        static let tooLarge = ImportError("This book is too large to import.")
        static let unsupported = ImportError("This EPUB is stored in a way Language Ape can't read.")
        static let tooManyPages = ImportError(
            "This book is too long to import: it would make more than \(maxPages.formatted()) pages.")
    }

    private static func importError(for failure: ZipArchive.Failure) -> ImportError {
        switch failure {
        case .notAZip, .malformed: Message.notAnEPUB
        case .zip64Unsupported, .tooLarge: Message.tooLarge
        case .unsupported: Message.unsupported
        }
    }

    private static func read(_ path: String, from archive: ZipArchive) throws -> Data? {
        do {
            return try archive.contents(at: path)
        } catch let failure as ZipArchive.Failure {
            throw importError(for: failure)
        }
    }

    // MARK: - Container, encryption and package

    /// The package document named by `META-INF/container.xml`, or the archive's first `.opf` file.
    private static func rootfilePath(in archive: ZipArchive) -> String? {
        if let data = try? archive.contents(at: "META-INF/container.xml"),
           let elements = XMLElements(data) {
            let rootfiles = elements.all.filter { $0.name == "rootfile" }
            let preferred = rootfiles.first { $0.attributes["media-type"] == "application/oebps-package+xml" }
            if let path = (preferred ?? rootfiles.first)?.attributes["full-path"], !path.isEmpty {
                return resolve(path, relativeTo: "")
            }
        }
        return archive.entries.first { $0.path.lowercased().hasSuffix(".opf") }?.path
    }

    /// Font obfuscation isn't DRM: it only scrambles embedded fonts.
    private static let fontObfuscation: Set<String> = [
        "http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC",
    ]

    /// Archive paths that `META-INF/encryption.xml` encrypts with anything but font obfuscation.
    private static func encryptedPaths(in archive: ZipArchive) -> Set<String> {
        guard let data = try? archive.contents(at: "META-INF/encryption.xml") else { return [] }
        guard let elements = XMLElements(data) else { return ["(unreadable encryption.xml)"] }
        var paths: Set<String> = []
        var algorithm: String?
        for element in elements.all {
            switch element.name {
            case "EncryptedData": algorithm = nil
            case "EncryptionMethod": algorithm = element.attributes["Algorithm"]
            case "CipherReference":
                if let uri = element.attributes["URI"], !fontObfuscation.contains(algorithm ?? "") {
                    paths.insert(resolve(uri, relativeTo: ""))
                }
            default: break
            }
        }
        return paths
    }

    /// Whether an encrypted file is something the reader needs, rather than a font or an image.
    private static func isContentPath(_ path: String) -> Bool {
        if path == "(unreadable encryption.xml)" { return true }
        let ext = (path as NSString).pathExtension.lowercased()
        return ["xhtml", "html", "htm", "xml", "opf", "ncx", "txt"].contains(ext)
    }

    private static func isHTML(mediaType: String, path: String) -> Bool {
        if !mediaType.isEmpty { return mediaType.lowercased().contains("html") }
        return ["xhtml", "html", "htm"].contains((path as NSString).pathExtension.lowercased())
    }

    private nonisolated struct Package {
        nonisolated struct Item { let href: String; let mediaType: String; let properties: [String] }
        nonisolated struct ItemRef { let idref: String; let isLinear: Bool }

        var title: String?
        var manifest: [String: Item] = [:]
        var spine: [ItemRef] = []

        init?(_ data: Data) {
            guard let elements = XMLElements(data) else { return nil }
            for element in elements.all {
                let attributes = element.attributes
                switch element.name {
                case "title" where title == nil:
                    let text = XHTMLText.normalize(element.text)
                    if !text.isEmpty { title = text }
                case "item":
                    guard let id = attributes["id"], let href = attributes["href"] else { continue }
                    manifest[id] = Item(href: href, mediaType: attributes["media-type"] ?? "",
                                        properties: (attributes["properties"] ?? "").split(separator: " ").map(String.init))
                case "itemref":
                    guard let idref = attributes["idref"] else { continue }
                    spine.append(ItemRef(idref: idref, isLinear: attributes["linear"]?.lowercased() != "no"))
                default: break
                }
            }
            guard !spine.isEmpty else { return nil }
        }
    }

    // MARK: - Paths

    private static func directory(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    /// An href resolved against a directory of the archive, without its fragment and percent-decoded.
    static func resolve(_ href: String, relativeTo base: String) -> String {
        var reference = Substring(href)
        if let cut = reference.firstIndex(where: { $0 == "#" || $0 == "?" }) { reference = reference[..<cut] }
        var components = reference.hasPrefix("/") ? [] : base.split(separator: "/").map(String.init)
        for part in reference.split(separator: "/") {
            switch part {
            case ".": continue
            case "..": if !components.isEmpty { components.removeLast() }
            default: components.append(part.removingPercentEncoding ?? String(part))
            }
        }
        return components.joined(separator: "/")
    }

    // MARK: - Project Gutenberg

    /// Project Gutenberg books wrap the text in an English header and licence, between
    /// "*** START OF THE PROJECT GUTENBERG EBOOK …" and "*** END OF THE PROJECT GUTENBERG EBOOK …".
    /// (Newer ones mark them `pg-boilerplate`, which `XHTMLText` skips.)
    private static func removingGutenbergBoilerplate(_ chapters: [[String]]) -> [[String]] {
        func isMarker(_ paragraph: String, _ word: String) -> Bool {
            paragraph.hasPrefix("***") && paragraph.range(of: #"^\*{3}\s*\#(word) OF (THE|THIS) PROJECT GUTENBERG"#,
                            options: [.regularExpression, .caseInsensitive]) != nil
        }
        var flat = chapters.enumerated().flatMap { chapter, paragraphs in paragraphs.map { (chapter, $0) } }
        if let start = flat.firstIndex(where: { isMarker($0.1, "START") }) { flat.removeSubrange(...start) }
        if let end = flat.firstIndex(where: { isMarker($0.1, "END") }) { flat.removeSubrange(end...) }
        guard flat.count != chapters.reduce(0, { $0 + $1.count }) else { return chapters }
        var result: [[String]] = []
        var lastChapter: Int?
        for (chapter, paragraph) in flat {
            if chapter != lastChapter { result.append([]); lastChapter = chapter }
            result[result.count - 1].append(paragraph)
        }
        return result
    }
}

// MARK: - XHTML → paragraphs

/// The paragraphs of an EPUB content document. Parsed as XML, with HTML named entities replaced
/// first; a document that still isn't well-formed XML falls back to crude tag stripping.
nonisolated struct XHTMLText {
    private(set) var paragraphs: [String] = []
    /// Most of the text is links (a table of contents page).
    private(set) var isMostlyLinks = false

    init(_ data: Data) {
        let source = XMLSource.prepare(data)
        let extractor = Extractor()
        let parser = XMLParser(data: Data(source.utf8))
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = extractor
        if parser.parse() {
            extractor.flush()
            paragraphs = extractor.paragraphs
            isMostlyLinks = extractor.linkCount >= 3
                && extractor.linkCharacters * 10 >= extractor.totalCharacters * 7
        } else {
            paragraphs = Self.strippingTags(source)
        }
    }

    /// Single spaces for any run of whitespace (no-break spaces included), soft hyphens and
    /// zero-width characters removed, trimmed.
    static func normalize(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        var pendingSpace = false
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0xAD, 0x200B, 0x200C, 0x200D, 0x2060, 0xFEFF: continue
            default: break
            }
            if scalar.properties.isWhitespace {
                pendingSpace = !result.isEmpty
                continue
            }
            if pendingSpace { result.unicodeScalars.append(" "); pendingSpace = false }
            result.unicodeScalars.append(scalar)
        }
        return result
    }

    // Elements whose content is never reading text.
    fileprivate static let skippedElements: Set<String> = [
        "head", "script", "style", "nav", "svg", "math", "img", "image", "rt", "rp", "noscript", "template",
        "object", "embed", "video", "audio", "iframe", "canvas", "map", "button", "select", "textarea", "input",
    ]
    // `epub:type` / `role` values whose content isn't reading text: notes, page numbers, navigation.
    fileprivate static let skippedTypes: Set<String> = [
        "footnote", "footnotes", "endnote", "endnotes", "rearnote", "rearnotes", "note", "pagebreak",
        "toc", "landmarks", "page-list", "doc-footnote", "doc-endnote", "doc-endnotes", "doc-pagebreak",
        "doc-toc", "doc-pagelist",
    ]
    fileprivate static let blockElements: Set<String> = [
        "html", "body", "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "ul", "ol", "dl", "dd", "dt",
        "blockquote", "tr", "table", "thead", "tbody", "tfoot", "caption", "section", "article", "header",
        "footer", "main", "aside", "figure", "figcaption", "pre", "hr", "address", "center", "hgroup",
        "details", "summary", "form", "fieldset", "legend", "title",
    ]

    private nonisolated final class Extractor: NSObject, XMLParserDelegate {
        var paragraphs: [String] = []
        var linkCount = 0
        var linkCharacters = 0
        var totalCharacters = 0
        private var current = ""
        private var skipDepth = 0
        private var openLinks: [Bool] = []   // per open element: is it a link?

        func flush() {
            let text = XHTMLText.normalize(current)
            if !text.isEmpty { paragraphs.append(text) }
            current = ""
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            if skipDepth > 0 { skipDepth += 1; return }
            let name = localName(elementName)
            if isSkipped(name, attributes) { skipDepth = 1; return }
            switch name {
            case "br": current += " "
            case "td", "th": current += " "
            default: if XHTMLText.blockElements.contains(name) { flush() }
            }
            let isLink = name == "a" && attributes["href"] != nil
            if isLink { linkCount += 1 }
            openLinks.append(isLink)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?) {
            if skipDepth > 0 { skipDepth -= 1; return }
            let name = localName(elementName)
            if XHTMLText.blockElements.contains(name) { flush() } else if name == "td" || name == "th" { current += " " }
            if !openLinks.isEmpty { openLinks.removeLast() }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard skipDepth == 0 else { return }
            current += string
            let visible = string.unicodeScalars.reduce(0) { $0 + ($1.properties.isWhitespace ? 0 : 1) }
            totalCharacters += visible
            if openLinks.contains(true) { linkCharacters += visible }
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            self.parser(parser, foundCharacters: String(decoding: CDATABlock, as: UTF8.self))
        }

        private func localName(_ name: String) -> String {
            let local = name.lastIndex(of: ":").map { name[name.index(after: $0)...] } ?? Substring(name)
            return local.lowercased()
        }

        private func isSkipped(_ name: String, _ attributes: [String: String]) -> Bool {
            if XHTMLText.skippedElements.contains(name) { return true }
            for (key, value) in attributes {
                switch localName(key) {
                case "type", "role":
                    if value.split(separator: " ").contains(where: { XHTMLText.skippedTypes.contains($0.lowercased()) }) {
                        return true
                    }
                case "id":
                    if value.hasPrefix("pg-header") || value.hasPrefix("pg-footer") { return true }
                case "class":
                    if value.split(separator: " ").contains("pg-boilerplate") { return true }
                default: break
                }
            }
            return false
        }
    }

    // MARK: Fallback

    /// Paragraphs of a document that isn't well-formed XML (old HTML with unclosed tags): drop
    /// non-text elements, break at block tags, strip the rest.
    static func strippingTags(_ source: String) -> [String] {
        let separator = "\u{1E}"
        var text = source
        func replace(_ pattern: String, with replacement: String) {
            text = text.replacingOccurrences(of: pattern, with: replacement,
                                             options: [.regularExpression, .caseInsensitive])
        }
        replace(#"<!--[\s\S]*?-->"#, with: " ")
        replace(#"<(head|script|style|nav|svg|math|title)\b[\s\S]*?</\1\s*>"#, with: separator)
        replace(#"<br\b[^>]*>"#, with: " ")
        replace(#"</?(p|div|h[1-6]|li|ul|ol|dl|dd|dt|blockquote|tr|table|section|article|header|footer|main|aside|figure|figcaption|pre|hr|body|center)\b[^>]*>"#,
                with: separator)
        replace(#"<[^>]*>"#, with: "")
        text = XMLSource.replacingEntities(in: text, forXML: false)
        return text.components(separatedBy: separator).map(normalize).filter { !$0.isEmpty }
    }
}

// MARK: - Small XML documents (container, encryption, package)

/// Every element of a small XML document in document order, with local names, attributes keyed by
/// local name, and the element's own text.
nonisolated struct XMLElements {
    nonisolated struct Element { let name: String; let attributes: [String: String]; var text: String }
    let all: [Element]

    init?(_ data: Data) {
        let collector = Collector()
        let parser = XMLParser(data: Data(XMLSource.prepare(data).utf8))
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = collector
        guard parser.parse() else { return nil }
        all = collector.elements
    }

    private nonisolated final class Collector: NSObject, XMLParserDelegate {
        var elements: [Element] = []
        private var open: [Int] = []

        private func local(_ name: String) -> String {
            name.lastIndex(of: ":").map { String(name[name.index(after: $0)...]) } ?? name
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            var localAttributes: [String: String] = [:]
            for (key, value) in attributes where localAttributes[local(key)] == nil {
                localAttributes[local(key)] = value
            }
            open.append(elements.count)
            elements.append(Element(name: local(elementName), attributes: localAttributes, text: ""))
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?) {
            if !open.isEmpty { open.removeLast() }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if let top = open.last { elements[top].text += string }
        }
    }
}

// MARK: - Decoding and entities

nonisolated enum XMLSource {
    /// The document as a string ready for `XMLParser` as UTF-8: decoded from its declared or detected
    /// encoding, without its XML declaration and DOCTYPE (so nothing external is ever loaded), and
    /// with HTML named entities, which XML doesn't know without the DTD, replaced by their characters.
    static func prepare(_ data: Data) -> String {
        var text = decode(data)
        if let declaration = text.range(of: #"^\s*<\?xml[^>]*\?>"#, options: .regularExpression) {
            text.removeSubrange(declaration)
        }
        if let doctype = text.range(of: #"<!DOCTYPE[^>\[]*(\[[^\]]*\])?\s*>"#,
                                    options: [.regularExpression, .caseInsensitive]) {
            text.removeSubrange(doctype)
        }
        return replacingEntities(in: text, forXML: true)
    }

    static func decode(_ data: Data) -> String {
        let bytes = [UInt8](data.prefix(4))
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]),
           let text = String(data: data, encoding: .utf16) {
            return text
        }
        var body = data
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { body = data.dropFirst(3) }
        let head = String(decoding: data.prefix(200), as: UTF8.self).lowercased()
        let declaresLatin = head.range(of: #"encoding\s*=\s*["'](iso-8859-1|iso-8859-15|latin-?1|windows-1252|cp1252)"#,
                                       options: .regularExpression) != nil
        if !declaresLatin, let text = String(data: body, encoding: .utf8) { return text }
        return String(data: body, encoding: .windowsCP1252) ?? String(decoding: body, as: UTF8.self)
    }

    /// Replace character references. For XML, the five XML entities stay, other named and numeric
    /// references become the characters they stand for (re-escaped where XML needs it), and a bare
    /// `&` becomes `&amp;`. Unknown named entities are dropped.
    static func replacingEntities(in text: String, forXML: Bool) -> String {
        guard text.contains("&") else { return text }
        let scalars = text.unicodeScalars
        var result = String.UnicodeScalarView()
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let scalar = scalars[index]
            guard scalar == "&" else {
                result.append(scalar)
                index = scalars.index(after: index)
                continue
            }
            var end = scalars.index(after: index)
            var name = String.UnicodeScalarView()
            while end < scalars.endIndex, name.count < 32, isEntityScalar(scalars[end]) {
                name.append(scalars[end])
                end = scalars.index(after: end)
            }
            guard end < scalars.endIndex, scalars[end] == ";", !name.isEmpty else {
                result.append(contentsOf: (forXML ? "&amp;" : "&").unicodeScalars)
                index = scalars.index(after: index)
                continue
            }
            let entity = String(name)
            index = scalars.index(after: end)
            if forXML, xmlEntities.keys.contains(entity) {
                result.append(contentsOf: "&\(entity);".unicodeScalars)
                continue
            }
            guard let character = resolve(entity) else { continue }   // unknown: drop
            if forXML, let escaped = xmlEscapes[character] {
                result.append(contentsOf: escaped.unicodeScalars)
            } else {
                result.append(character)
            }
        }
        return String(result)
    }

    private static func isEntityScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x23: true   // 0-9 A-Z a-z #
        default: false
        }
    }

    private static func resolve(_ entity: String) -> Unicode.Scalar? {
        guard entity.hasPrefix("#") else { return xmlEntities[entity] ?? htmlEntities[entity] }
        let digits = entity.dropFirst()
        let value: UInt32? = digits.first == "x" || digits.first == "X"
            ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits, radix: 10)
        guard let value else { return nil }
        // Windows-1252 code points written as numbers (&#150; for an en dash), as browsers read them.
        if (0x80...0x9F).contains(value),
           let mapped = String(data: Data([UInt8(value)]), encoding: .windowsCP1252)?.unicodeScalars.first {
            return mapped
        }
        guard value == 0x9 || value == 0xA || value == 0xD || value >= 0x20 else { return nil }
        return Unicode.Scalar(value)
    }

    private static let xmlEscapes: [Unicode.Scalar: String] = [
        "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&apos;",
    ]
    private static let xmlEntities: [String: Unicode.Scalar] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
    ]

    /// HTML's Latin-1 entities (U+00A0…U+00FF in order) plus the common typographic and symbol ones.
    private static let htmlEntities: [String: Unicode.Scalar] = {
        let latin1 = """
            nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn \
            sup2 sup3 acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave \
            Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml \
            ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN \
            szlig agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute \
            icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml \
            yacute thorn yuml
            """.split(separator: " ")
        var table: [String: Unicode.Scalar] = [:]
        for (offset, name) in latin1.enumerated() { table[String(name)] = Unicode.Scalar(UInt32(0xA0 + offset)) }
        let others: [String: UInt32] = [
            "OElig": 0x152, "oelig": 0x153, "Scaron": 0x160, "scaron": 0x161, "Yuml": 0x178, "fnof": 0x192,
            "circ": 0x2C6, "tilde": 0x2DC, "ensp": 0x2002, "emsp": 0x2003, "thinsp": 0x2009, "zwnj": 0x200C,
            "zwj": 0x200D, "lrm": 0x200E, "rlm": 0x200F, "ndash": 0x2013, "mdash": 0x2014, "horbar": 0x2015,
            "lsquo": 0x2018, "rsquo": 0x2019, "sbquo": 0x201A, "ldquo": 0x201C, "rdquo": 0x201D,
            "bdquo": 0x201E, "dagger": 0x2020, "Dagger": 0x2021, "bull": 0x2022, "hellip": 0x2026,
            "permil": 0x2030, "prime": 0x2032, "Prime": 0x2033, "lsaquo": 0x2039, "rsaquo": 0x203A,
            "oline": 0x203E, "frasl": 0x2044, "euro": 0x20AC, "trade": 0x2122, "larr": 0x2190,
            "uarr": 0x2191, "rarr": 0x2192, "darr": 0x2193, "harr": 0x2194, "minus": 0x2212,
            "lowast": 0x2217, "infin": 0x221E, "ne": 0x2260, "le": 0x2264, "ge": 0x2265, "asymp": 0x2248,
            "loz": 0x25CA, "spades": 0x2660, "clubs": 0x2663, "hearts": 0x2665, "diams": 0x2666,
            "sdot": 0x22C5, "deg": 0xB0, "nbsp": 0xA0, "shy": 0xAD, "dash": 0x2010, "hyphen": 0x2010,
            "numsp": 0x2007, "puncsp": 0x2008, "hairsp": 0x200A, "nobreak": 0x2060, "NewLine": 0xA,
            "Tab": 0x9, "laquo": 0xAB, "raquo": 0xBB, "apos": 0x27,
        ]
        for (name, value) in others { table[name] = Unicode.Scalar(value) }
        return table
    }()
}
