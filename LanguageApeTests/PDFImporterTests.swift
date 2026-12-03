import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
@testable import LanguageApe

/// Importing PDFs: text pages rebuilt into paragraphs, scanned pages kept as images for OCR.
struct PDFImporterTests {
    private let first = "Het was een koude ochtend in Amsterdam. De grachten lagen stil en de eerste fietsers reden over de bruggen naar hun werk."
    private let second = "Anna liep langs het water naar de bakker op de hoek. Ze kocht twee broodjes en een krant voor haar opa."
    private let third = "In de middag ging het regenen. Iedereen zocht een droge plek in een café of onder een luifel bij de markt."
    private let fourth = "Pas tegen de avond brak de zon weer door. De stad werd langzaam weer wakker en de terrassen liepen vol."

    @Test func rebuildsParagraphsAndKeepsPageOrder() async throws {
        let data = PDFFixture.make(pages: [
            .text([first, second], footer: "1"),
            .text([third, fourth], footer: "2"),
        ])
        let document = try await PDFImporter.document(from: data)
        #expect(document.pages == [
            .text("\(first)\n\n\(second)"),
            .text("\(third)\n\n\(fourth)"),
        ])
    }

    @Test func joinsWordsHyphenatedAtALineEnd() async throws {
        let data = PDFFixture.make(pages: [
            .text(["De fietsen stonden nog vast aan de brug-\nleuning bij het water.", second]),
        ])
        let text = try #require(try await PDFImporter.document(from: data).pages.first?.text)
        #expect(text == "De fietsen stonden nog vast aan de brugleuning bij het water.\n\n\(second)")
    }

    @Test func pagesWithoutTextBecomeImagesForOCR() async throws {
        let data = PDFFixture.make(pages: [.text([first, second]), .picture, .text([third])])
        let document = try await PDFImporter.document(from: data)
        try #require(document.pages.count == 3)
        #expect(document.pages[0].text != nil)
        #expect(document.pages[2].text == third)

        let scanned = document.pages[1]
        #expect(scanned.text == nil)
        let jpeg = try #require(scanned.imageData)
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.jpeg")
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(max(image.width, image.height) == 2000)
        #expect(image.height > image.width)   // portrait, like the page
    }

    @Test func aFewStrayCharactersCountAsNoText() async throws {
        let data = PDFFixture.make(pages: [.text(["4"])])
        let document = try await PDFImporter.document(from: data)
        #expect(document.pages.count == 1)
        #expect(document.pages[0].text == nil)
        #expect(document.pages[0].imageData != nil)
    }

    @Test func removesRunningHeadersAndPageNumbers() async throws {
        let data = PDFFixture.make(pages: [
            .text(["Hoofdstuk een", first, second], footer: "blz. 7"),
            .text(["Hoofdstuk een", third, fourth], footer: "blz. 8"),
        ])
        let document = try await PDFImporter.document(from: data)
        #expect(document.pages.map(\.text) == ["\(first)\n\n\(second)", "\(third)\n\n\(fourth)"])
    }

    @Test func usesAMeaningfulTitle() async throws {
        let data = PDFFixture.make(pages: [.text(["Een dag in de stad", first, second])], title: "Een dag in de stad")
        let document = try await PDFImporter.document(from: data)
        #expect(document.title == "Een dag in de stad")
        // The title heading on the first page isn't repeated in the text.
        #expect(document.pages.first?.text == "\(first)\n\n\(second)")
    }

    @Test(arguments: [nil, "", "  ", "Untitled", "untitled-1", "Document1", "Naamloos", "doc1.pdf",
                      "Microsoft Word - verhaal.docx", "Microsoft PowerPoint - les 3", "scan_0042.PDF"])
    func ignoresPlaceholderTitles(_ raw: String?) {
        #expect(PDFImporter.meaningfulTitle(raw) == nil)
    }

    @Test func keepsRealTitles() {
        #expect(PDFImporter.meaningfulTitle("  De Avonden ") == "De Avonden")
        #expect(PDFImporter.meaningfulTitle("Documenten van de reis") == "Documenten van de reis")
    }

    @Test func untitledPDFHasNoTitle() async throws {
        let document = try await PDFImporter.document(from: PDFFixture.make(pages: [.text([first])], title: "Untitled"))
        #expect(document.title == nil)
    }

    @Test func passwordProtectedPDFIsRejected() async {
        let data = PDFFixture.make(pages: [.text([first])], userPassword: "geheim")
        let error = await #expect(throws: ImportError.self) { try await PDFImporter.document(from: data) }
        #expect(error?.message.contains("password") == true)
    }

    @Test func aPDFWithOnlyAnOwnerPasswordOpens() async throws {
        let data = PDFFixture.make(pages: [.text([first])], userPassword: "", ownerPassword: "eigenaar")
        let document = try await PDFImporter.document(from: data)
        #expect(document.pages == [.text(first)])
    }

    @Test func garbageDataIsRejected() async {
        await #expect(throws: ImportError.self) {
            try await PDFImporter.document(from: Data("dit is geen pdf".utf8))
        }
        await #expect(throws: ImportError.self) { try await PDFImporter.document(from: Data()) }
    }

    @Test func aPDFWithoutPagesIsRejected() async {
        // CoreGraphics always writes at least one page, so this one is written by hand.
        let empty = """
            %PDF-1.4
            1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
            2 0 obj << /Type /Pages /Kids [] /Count 0 >> endobj
            trailer << /Root 1 0 R >>
            %%EOF
            """
        await #expect(throws: ImportError.self) { try await PDFImporter.document(from: Data(empty.utf8)) }
    }

    @Test func tooManyPagesIsRejected() async {
        let data = PDFFixture.make(pages: Array(repeating: .blank, count: PDFImporter.maxPages + 1))
        let error = await #expect(throws: ImportError.self) { try await PDFImporter.document(from: data) }
        #expect(error?.message.contains("\(PDFImporter.maxPages)") == true)
    }

    // MARK: - Line grouping

    private func line(_ text: String, y: CGFloat, x: CGFloat = 72, height: CGFloat = 12) -> RecognizedLine {
        RecognizedLine(text: text, box: CGRect(x: x, y: y, width: 300, height: height))
    }

    @Test func indentedLinesStartParagraphsWithoutExtraSpacing() {
        let lines = [
            line("Het regende.", y: 700),
            line("Anna bleef", y: 685, x: 90),
            line("thuis.", y: 670),
            line("Ze las een boek.", y: 655),
        ]
        #expect(PDFImporter.paragraphs(from: lines) == ["Het regende.", "Anna bleef thuis. Ze las een boek."])
    }

    @Test func aHeadingIsItsOwnParagraph() {
        let lines = [
            line("Hoofdstuk 1", y: 700, height: 20),
            line("Het regende de", y: 680),
            line("hele dag.", y: 665),
        ]
        #expect(PDFImporter.paragraphs(from: lines) == ["Hoofdstuk 1", "Het regende de hele dag."])
    }

    @Test func aSentenceContinuesIntoTheNextColumn() {
        let lines = [
            line("Het regende de", y: 100),
            line("hele dag en", y: 85),
            line("de straten", y: 700, x: 320),
            line("waren nat.", y: 685, x: 320),
            line("Toen kwam de zon.", y: 700 - 300, x: 320),
        ]
        #expect(PDFImporter.paragraphs(from: lines)
                == ["Het regende de hele dag en de straten waren nat.", "Toen kwam de zon."])
    }

    @Test func junkTextLayersDontCountAsText() {
        #expect(PDFImporter.hasUsableText("Een kop koffie"))
        #expect(!PDFImporter.hasUsableText("12"))
        #expect(!PDFImporter.hasUsableText(String(repeating: "\u{E001}", count: 9) + "ab c"))
    }
}

/// Builds PDFs at test time: CoreText paragraphs on A4 pages, or a page with only a drawing.
private enum PDFFixture {
    enum Page {
        /// Paragraphs top to bottom in a narrow column, so they wrap over several lines, and an
        /// optional centred footer (a page number).
        case text([String], footer: String? = nil)
        /// A drawn shape and no text, like a scanned page.
        case picture
        case blank
    }

    static let pageSize = CGSize(width: 595, height: 842)

    static func make(pages: [Page], title: String? = nil, userPassword: String? = nil,
                     ownerPassword: String? = nil) -> Data {
        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        var info: [CFString: Any] = [:]
        if let title { info[kCGPDFContextTitle] = title }
        if let userPassword {
            info[kCGPDFContextUserPassword] = userPassword
            info[kCGPDFContextOwnerPassword] = ownerPassword ?? userPassword
        }
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, info as CFDictionary)
        else { return Data() }

        for page in pages {
            context.beginPDFPage(nil)
            switch page {
            case .text(let paragraphs, let footer):
                var top = pageSize.height - 72
                for paragraph in paragraphs {
                    top = draw(paragraph, in: context, top: top) - 14
                }
                if let footer {
                    _ = draw(footer, in: context, top: 60, x: pageSize.width / 2 - 20, width: 40)
                }
            case .picture:
                context.setFillColor(CGColor(gray: 0.3, alpha: 1))
                context.fill(CGRect(x: 100, y: 300, width: 300, height: 400))
                context.setStrokeColor(CGColor(gray: 0, alpha: 1))
                context.stroke(CGRect(x: 72, y: 72, width: 451, height: 698))
            case .blank:
                break
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    /// Draw `text` with its top at `top`; returns the bottom of the drawn text.
    private static func draw(_ text: String, in context: CGContext, top: CGFloat,
                             x: CGFloat = 72, width: CGFloat = 300) -> CGFloat {
        let font = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
        let string = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
        ])
        let framesetter = CTFramesetterCreateWithAttributedString(string)
        let fitted = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(), nil, CGSize(width: width, height: .greatestFiniteMagnitude), nil)
        let rect = CGRect(x: x, y: top - ceil(fitted.height), width: width, height: ceil(fitted.height))
        CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(), CGPath(rect: rect, transform: nil), nil),
                    context)
        return rect.minY
    }
}
