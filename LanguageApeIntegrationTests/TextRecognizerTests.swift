import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import LanguageApe

/// Renders known text into an image, runs on-device OCR, and checks the result is close to the input.
struct TextRecognizerTests {
    static let dutch = """
        Het kleine dorp was stil die ochtend. Maria liep met haar broer naar de markt, \
        op zoek naar vers brood en fruit voor het hele gezin.
        """

    @Test func recognizesDutchParagraph() async throws {
        // At 48pt Vision's .accurate detector has returned nothing for a similar image inside the
        // app host (it works from a CLI and at .fast); 56pt exercises the pipeline.
        let image = try #require(PageRenderer.text(Self.dutch, fontName: "Helvetica", fontSize: 56))
        let text = try await TextRecognizer.recognize(image: image)
        #expect(OCRMatch.recall(of: Self.dutch, in: text) >= 0.85, "OCR returned: \(text)")
    }

    @Test func keepsDutchAccentsAndApostrophes() async throws {
        let sentence = "Hij drinkt 's avonds één kopje thee in het café."
        let image = try #require(PageRenderer.text(sentence, fontName: "Helvetica", fontSize: 56))
        let text = try await TextRecognizer.recognize(image: image)
        #expect(text.contains("café") || text.contains("één"), "Accents lost: \(text)")
        #expect(OCRMatch.recall(of: sentence, in: text) >= 0.8, "OCR returned: \(text)")
    }

    @Test func joinsHyphenatedLineBreaks() async throws {
        // A narrow page forces "boterhammen" to break with a hyphen, as in a printed book.
        let image = try #require(PageRenderer.text("Ze aten boter-\nhammen met kaas.", fontName: "Helvetica",
                                                   fontSize: 56, size: CGSize(width: 900, height: 500)))
        let text = try await TextRecognizer.recognize(image: image)
        #expect(text.contains("boterhammen"), "OCR returned: \(text)")
    }

    @Test func recognizesFromEncodedImageData() async throws {
        let image = try #require(PageRenderer.text("Hallo wereld, goedemorgen.", fontName: "Helvetica", fontSize: 56))
        let data = try #require(PageImageProcessing.jpegData(from: image))
        let text = try await TextRecognizer.recognize(imageData: data)
        #expect(text.lowercased().contains("hallo"), "OCR returned: \(text)")
    }

    @Test func blankPageThrows() async throws {
        let image = try #require(PageRenderer.text("", fontName: "Helvetica", fontSize: 48))
        await #expect(throws: (any Error).self) {
            _ = try await TextRecognizer.recognize(image: image)
        }
    }

    @Test func pageImagesAreDownscaledToMaxDimension() async throws {
        let wide = try #require(PageRenderer.text("Tekst", fontName: "Helvetica", fontSize: 48,
                                            size: CGSize(width: 4000, height: 1000)))
        let png = try #require(PageRenderer.pngData(wide))
        let jpeg = try #require(await PageImageProcessing.pageJPEG(from: png))
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(max(decoded.width, decoded.height) == PageImageProcessing.maxPixelDimension)
        #expect(decoded.width > decoded.height)
    }
}
