import CoreGraphics
import Foundation
import PDFKit

/// Turns a PDF into an `ImportedDocument`: one page per PDF page, in order. Pages with a usable text
/// layer become text with real paragraphs; scanned pages become JPEG images for the review screen to OCR.
nonisolated enum PDFImporter {
    /// The most pages one import may have, so a huge PDF doesn't tie up the app.
    static let maxPages = 300
    /// The long side, in pixels, of a page rendered for OCR.
    static let renderedLongSide: CGFloat = 2000

    /// Throws `ImportError` with a learner-facing message for unreadable, encrypted/locked or empty PDFs.
    @concurrent
    static func document(from data: Data) async throws -> ImportedDocument {
        guard let pdf = PDFDocument(data: data) else {
            throw ImportError("This file couldn't be opened as a PDF.")
        }
        if pdf.isLocked, !pdf.unlock(withPassword: "") {
            throw ImportError("This PDF is password-protected. Remove the password and import it again.")
        }
        let count = pdf.pageCount
        guard count > 0 else { throw ImportError("This PDF has no pages.") }
        guard count <= maxPages else {
            throw ImportError("This PDF has \(count) pages. Language Ape can import PDFs of up to \(maxPages) pages.")
        }

        let title = meaningfulTitle(pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)
        var paragraphsByPage: [[String]?] = []   // nil: the page needs OCR
        var images: [Int: Data] = [:]
        for index in 0..<count {
            try Task.checkCancellation()
            guard let page = pdf.page(at: index) else { continue }
            autoreleasepool {
                let found = paragraphs(of: page)
                if !found.isEmpty {
                    paragraphsByPage.append(found)
                } else if let jpeg = render(page) {
                    images[paragraphsByPage.count] = jpeg
                    paragraphsByPage.append(nil)
                }
            }
        }

        let pages = clean(paragraphsByPage, title: title).enumerated().compactMap { index, paragraphs in
            if let paragraphs { return ImportedPage.text(paragraphs.joined(separator: "\n\n")) }
            return images[index].map(ImportedPage.image)
        }
        guard !pages.isEmpty else { throw ImportError("Language Ape couldn't read any pages in this PDF.") }
        return ImportedDocument(title: title, pages: pages)
    }

    // MARK: - Text pages

    /// The page's paragraphs, or empty when it has no usable text layer (a scan, or junk text).
    static func paragraphs(of page: PDFPage) -> [String] {
        guard hasUsableText(page.string ?? "") else { return [] }
        let lines = (page.selection(for: page.bounds(for: .cropBox))?.selectionsByLine() ?? [])
            .compactMap { selection -> RecognizedLine? in
                let text = normalize(selection.string ?? "")
                guard !text.isEmpty else { return nil }
                return RecognizedLine(text: text, box: selection.bounds(for: page))
            }
        return paragraphs(from: lines)
    }

    /// Group lines, in the PDF's reading order, into paragraphs. A paragraph starts after a gap wider
    /// than the usual line spacing, at a change of font size (a heading), or at an indented line that
    /// follows the end of a sentence. Lines within a paragraph are joined by `ParagraphAssembler`,
    /// which also rejoins words hyphenated at a line end.
    static func paragraphs(from lines: [RecognizedLine]) -> [String] {
        guard !lines.isEmpty else { return [] }
        let heights = lines.map(\.box.height).sorted()
        let lineHeight = max(heights[heights.count / 2], 1)
        let pitches = zip(lines, lines.dropFirst())
            .map { $0.box.minY - $1.box.minY }
            .filter { $0 > lineHeight * 0.5 && $0 < lineHeight * 3 }
            .sorted()
        // The usual line spacing: the lower quartile, since a page of short paragraphs may have
        // nearly as many paragraph gaps as line breaks.
        let pitch = pitches.isEmpty ? lineHeight * 1.2 : pitches[pitches.count / 4]

        var groups: [[String]] = [[lines[0].text]]
        for (previous, line) in zip(lines, lines.dropFirst()) {
            if startsParagraph(line, after: previous, pitch: pitch) {
                groups.append([line.text])
            } else {
                groups[groups.count - 1].append(line.text)
            }
        }
        return groups
            .map { ParagraphAssembler.joinLines($0, joinHyphens: true, separator: " ") }
            .filter { !$0.isEmpty }
    }

    private static func startsParagraph(_ line: RecognizedLine, after previous: RecognizedLine,
                                        pitch: CGFloat) -> Bool {
        let height = max(min(line.box.height, previous.box.height), 1)
        let endsSentence = previous.text.last.map { sentenceEnders.contains($0) } ?? false
        let drop = previous.box.minY - line.box.minY
        // The text moved up: a new column or text box. Carry on mid-sentence, else start afresh.
        if drop <= 0 { return endsSentence }
        if drop > pitch * 1.4 { return true }
        // A heading, caption or footnote in another size.
        if max(line.box.height, previous.box.height) > height * 1.3 { return true }
        // A first-line indent.
        return endsSentence && line.box.minX > previous.box.minX + height * 0.8
    }

    private static let sentenceEnders: Set<Character> = [".", "!", "?", "…", ":", "\"", "”", "’", "»", ")"]

    /// At least a few letters, and mostly real characters rather than unmapped glyph codes.
    static func hasUsableText(_ text: String) -> Bool {
        let visible = text.filter { !$0.isWhitespace }
        let letters = visible.filter(\.isLetter).count
        return letters >= 3 && Double(letters) >= Double(visible.count) * 0.3
    }

    /// Trim the line, spell out typographic ligatures and use a plain hyphen at the line end.
    private static func normalize(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        for (ligature, letters) in ligatures {
            text = text.replacingOccurrences(of: ligature, with: letters)
        }
        if let last = text.last, last == "\u{2010}" || last == "\u{2011}" {
            text.removeLast()
            text.append("-")
        }
        return text
    }

    private static let ligatures: [(String, String)] = [
        ("\u{FB00}", "ff"), ("\u{FB01}", "fi"), ("\u{FB02}", "fl"), ("\u{FB03}", "ffi"), ("\u{FB04}", "ffl"),
    ]

    /// Drop page numbers and the title repeated at the page edges, then running headers and
    /// footers that recur across pages. Image pages (nil) are left for OCR and the review screen.
    static func clean(_ pages: [[String]?], title: String?) -> [[String]?] {
        var result = pages.map { $0.map { PageCleaner.clean($0, title: title) } }
        let textIndices = result.indices.filter { result[$0] != nil }
        let cleaned = PageCleaner.removeRunningHeaders(textIndices.compactMap { result[$0] })
        for (index, paragraphs) in zip(textIndices, cleaned) { result[index] = paragraphs }
        return result
    }

    // MARK: - Scanned pages

    /// The page drawn on white at about `renderedLongSide` pixels on its long side, as JPEG.
    static func render(_ page: PDFPage) -> Data? {
        let bounds = page.bounds(for: .cropBox)
        let size = page.rotation % 180 == 0 ? bounds.size : CGSize(width: bounds.height, height: bounds.width)
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = renderedLongSide / max(size.width, size.height)
        let width = max(Int((size.width * scale).rounded()), 1)
        let height = max(Int((size.height * scale).rounded()), 1)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)   // applies the page's rotation
        return context.makeImage().flatMap { PageImageProcessing.jpegData(from: $0) }
    }

    // MARK: - Title

    /// The PDF's title attribute, unless it's empty, a placeholder or a file name
    /// ("Untitled", "Document1", "doc1.pdf", "Microsoft Word - verhaal.docx").
    static func meaningfulTitle(_ raw: String?) -> String? {
        guard let title = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              title.filter(\.isLetter).count >= 2 else { return nil }
        let lowered = title.lowercased()
        if lowered.wholeMatch(of: placeholderPattern) != nil { return nil }
        if lowered.firstMatch(of: fileNamePattern) != nil { return nil }
        if lowered.hasPrefix("microsoft ") && lowered.contains(" - ") { return nil }
        return title
    }

    nonisolated(unsafe) private static let placeholderPattern =
        /(?:untitled|naamloos|zonder titel|no title|document|doc|title|titel|presentation)[\s_\-]*\d*/

    nonisolated(unsafe) private static let fileNamePattern =
        /\.(?:pdf|docx?|odt|rtf|txt|pages|key|pptx?|xlsx?|indd|tex|dvi|ps|html?|qxp|epub)$/
}
