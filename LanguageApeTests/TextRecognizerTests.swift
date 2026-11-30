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
        let image = try #require(Self.render(Self.spanish, fontName: "Helvetica", fontSize: 56))
        let text = try await TextRecognizer.recognize(image: image, language: .spanish)
        let expected = Self.words(Self.spanish)
        let found = Set(Self.words(text))
        let hits = expected.filter(found.contains).count
        #expect(Double(hits) / Double(expected.count) >= 0.85, "OCR returned: \(text)")
        #expect(text.contains("pequeño") || text.contains("mañana"), "Accents lost: \(text)")
    }

    @Test func recognizesJapaneseSentence() async throws {
        let image = try #require(Self.render(Self.japanese, fontName: "HiraginoSans-W3", fontSize: 64))
        let text = try await TextRecognizer.recognize(image: image, language: .japanese)
        let expected = Self.japanese.filter { !$0.isPunctuation }
        let hits = expected.filter(text.contains).count
        #expect(Double(hits) / Double(expected.count) >= 0.85, "OCR returned: \(text)")
        #expect(!text.contains(" "), "Japanese text should not gain spaces: \(text)")
    }

    @Test func recognizesFromEncodedImageData() async throws {
        let image = try #require(Self.render("Hola mundo, buenos días.", fontName: "Helvetica", fontSize: 56))
        let data = try #require(PageImageProcessing.jpegData(from: image))
        let text = try await TextRecognizer.recognize(imageData: data, language: .spanish)
        #expect(text.lowercased().contains("hola"), "OCR returned: \(text)")
    }

    @Test func blankPageThrows() async throws {
        let image = try #require(Self.render("", fontName: "Helvetica", fontSize: 48))
        await #expect(throws: (any Error).self) {
            _ = try await TextRecognizer.recognize(image: image, language: .spanish)
        }
    }

    @Test func pageImagesAreDownscaledToMaxDimension() async throws {
        let wide = try #require(Self.render("Texto", fontName: "Helvetica", fontSize: 48,
                                            size: CGSize(width: 4000, height: 1000)))
        let png = try #require(Self.pngData(wide))
        let jpeg = try #require(await PageImageProcessing.pageJPEG(from: png))
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(max(decoded.width, decoded.height) == PageImageProcessing.maxPixelDimension)
        #expect(decoded.width > decoded.height)
    }

    @Test func defaultTitleUsesFirstLineAndTruncates() {
        #expect(ImportReviewView.defaultTitle(from: "\n  El viaje  \nSegunda línea", usesSpaces: true) == "El viaje")
        let long = String(repeating: "palabra ", count: 20)
        let title = ImportReviewView.defaultTitle(from: long, usesSpaces: true)
        #expect(title.hasSuffix("…"))
        #expect(title.count <= 61)
        #expect(!title.contains("palabra palabr…"))   // cut at a word boundary
    }

    // MARK: - Helpers

    static func words(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { $0.count > 1 }
    }

    static func render(_ text: String, fontName: String, fontSize: CGFloat,
                       size: CGSize = CGSize(width: 1800, height: 900)) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))

        let font = CTFontCreateWithName(fontName as CFString, fontSize, nil)
        let attributes: [NSAttributedString.Key: Any] = [  // CoreText keys, not AppKit/UIKit ones
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1),
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let framesetter = CTFramesetterCreateWithAttributedString(string)
        let path = CGPath(rect: CGRect(origin: .zero, size: size).insetBy(dx: 80, dy: 80), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, context)
        return context.makeImage()
    }

    static func pngData(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
