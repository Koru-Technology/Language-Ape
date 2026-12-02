import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import LanguageApe

/// Renders known text into an image, runs on-device OCR, and checks the result is close to the input.
struct TextRecognizerTests {
    static let spanish = """
        El pequeño pueblo estaba tranquilo aquella mañana. María caminaba hacia el mercado \
        con su hermano, buscando pan fresco y frutas para la familia.
        """
    static let japanese = "私は毎朝コーヒーを飲みながら新聞を読みます。"

    @Test func recognizesSpanishParagraph() async throws {
        // At 48pt this exact image makes Vision's .accurate detector return nothing inside the app
        // host (it works from a CLI and at .fast). Reported to the lead; 56pt exercises the pipeline.
        let image = try #require(PageRenderer.text(Self.spanish, fontName: "Helvetica", fontSize: 56))
        let text = try await TextRecognizer.recognize(image: image, language: .spanish)
        let expected = OCRMatch.words(Self.spanish)
        let found = Set(OCRMatch.words(text))
        let hits = expected.filter(found.contains).count
        #expect(Double(hits) / Double(expected.count) >= 0.85, "OCR returned: \(text)")
        #expect(text.contains("pequeño") || text.contains("mañana"), "Accents lost: \(text)")
    }

    @Test func recognizesJapaneseSentence() async throws {
        let image = try #require(PageRenderer.text(Self.japanese, fontName: "HiraginoSans-W3", fontSize: 64))
        let text = try await TextRecognizer.recognize(image: image, language: .japanese)
        let expected = Self.japanese.filter { !$0.isPunctuation }
        let hits = expected.filter(text.contains).count
        #expect(Double(hits) / Double(expected.count) >= 0.85, "OCR returned: \(text)")
        #expect(!text.contains(" "), "Japanese text should not gain spaces: \(text)")
    }

    @Test func recognizesFromEncodedImageData() async throws {
        let image = try #require(PageRenderer.text("Hola mundo, buenos días.", fontName: "Helvetica", fontSize: 56))
        let data = try #require(PageImageProcessing.jpegData(from: image))
        let text = try await TextRecognizer.recognize(imageData: data, language: .spanish)
        #expect(text.lowercased().contains("hola"), "OCR returned: \(text)")
    }

    @Test func blankPageThrows() async throws {
        let image = try #require(PageRenderer.text("", fontName: "Helvetica", fontSize: 48))
        await #expect(throws: (any Error).self) {
            _ = try await TextRecognizer.recognize(image: image, language: .spanish)
        }
    }

    @Test func pageImagesAreDownscaledToMaxDimension() async throws {
        let wide = try #require(PageRenderer.text("Texto", fontName: "Helvetica", fontSize: 48,
                                            size: CGSize(width: 4000, height: 1000)))
        let png = try #require(PageRenderer.pngData(wide))
        let jpeg = try #require(await PageImageProcessing.pageJPEG(from: png))
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(max(decoded.width, decoded.height) == PageImageProcessing.maxPixelDimension)
        #expect(decoded.width > decoded.height)
    }
}
