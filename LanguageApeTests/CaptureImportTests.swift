import Foundation
import Testing
@testable import LanguageApe

/// Import File…: PDFs, EPUBs and images go through their importers into one review request.
struct CaptureImportTests {
    private func write(_ data: Data, named name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "capture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try data.write(to: url)
        return url
    }

    private let paragraph = "Op zaterdag gaat Sanne met haar oma naar de markt in het centrum van de stad. Ze kopen kaas, brood en verse bloemen voor in de kamer."

    @Test func importsAPDFAndAnEPUBInOrder() async throws {
        let pdf = try write(PDFFixture.make(pages: [.text([paragraph])], title: "Naar de markt"), named: "markt.pdf")
        var book = TestEPUB()
        book.chapters = [.init(id: "c1", href: "c1.xhtml", body: "<p>Het was nog donker toen Frits van Egters wakker werd.</p>")]
        let epub = try write(book.data(), named: "avonden.EPUB")

        let controller = CaptureController()
        await controller.importFiles([pdf, epub])
        #expect(controller.errorMessage == nil)
        let request = try #require(controller.request)
        #expect(request.suggestedTitle == "Naar de markt", "The first file's title wins")
        #expect(request.pages.count == 2)
        #expect(request.pages[0].text?.hasPrefix("Op zaterdag") == true)
        #expect(request.pages[1].text == "Het was nog donker toen Frits van Egters wakker werd.")
        #expect(!controller.isLoading)
    }

    @Test func aBrokenFileShowsItsError() async throws {
        let bad = try write(Data("geen pdf".utf8), named: "kapot.pdf")
        let controller = CaptureController()
        await controller.importFiles([bad])
        #expect(controller.request == nil)
        #expect(controller.errorMessage == "This file couldn't be opened as a PDF.")
    }

    @Test func aBadLinkIsRejectedBeforeLoading() async {
        let controller = CaptureController()
        await controller.importArticle(from: "geen link")
        #expect(controller.request == nil)
        #expect(controller.errorMessage == "That doesn't look like a web link.")
    }
}
