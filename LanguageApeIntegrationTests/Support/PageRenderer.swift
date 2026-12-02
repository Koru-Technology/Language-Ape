import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Draws synthetic printed pages (heading, body paragraphs, page number) for OCR tests.
enum PageRenderer {
    struct Block {
        var text: String
        var fontName = "Helvetica"
        var fontSize: CGFloat = 40
        var centered = false
        /// Extra space above the block, in points.
        var spaceBefore: CGFloat = 36

        static func heading(_ text: String, fontName: String = "Helvetica-Bold", size: CGFloat = 64) -> Block {
            Block(text: text, fontName: fontName, fontSize: size, centered: true, spaceBefore: 0)
        }
        static func body(_ text: String, fontName: String = "Helvetica", size: CGFloat = 40) -> Block {
            Block(text: text, fontName: fontName, fontSize: size)
        }
        static func footer(_ text: String, size: CGFloat = 36) -> Block {
            Block(text: text, fontSize: size, centered: true, spaceBefore: 120)
        }
    }

    /// A portrait page with `blocks` stacked top to bottom.
    static func page(_ blocks: [Block], size: CGSize = CGSize(width: 1600, height: 2200),
                     margin: CGFloat = 120) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))

        let width = size.width - margin * 2
        var top = size.height - margin   // CoreText's origin is bottom-left
        for block in blocks {
            let framesetter = CTFramesetterCreateWithAttributedString(attributed(block))
            let fitted = CTFramesetterSuggestFrameSizeWithConstraints(
                framesetter, CFRange(), nil, CGSize(width: width, height: .greatestFiniteMagnitude), nil)
            top -= block.spaceBefore
            let rect = CGRect(x: margin, y: top - ceil(fitted.height), width: width, height: ceil(fitted.height))
            CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(), CGPath(rect: rect, transform: nil), nil),
                        context)
            top = rect.minY
        }
        return context.makeImage()
    }

    /// One block of text on a white landscape image.
    static func text(_ text: String, fontName: String, fontSize: CGFloat,
                     size: CGSize = CGSize(width: 1800, height: 900)) -> CGImage? {
        page([Block(text: text, fontName: fontName, fontSize: fontSize, spaceBefore: 0)], size: size, margin: 80)
    }

    static func jpegData(_ image: CGImage) -> Data? { encode(image, as: .jpeg) }
    static func pngData(_ image: CGImage) -> Data? { encode(image, as: .png) }

    private static func encode(_ image: CGImage, as type: UTType) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    private static func attributed(_ block: Block) -> NSAttributedString {
        let font = CTFontCreateWithName(block.fontName as CFString, block.fontSize, nil)
        var alignment: CTTextAlignment = block.centered ? .center : .left
        let style = withUnsafeBytes(of: &alignment) { pointer in
            var setting = CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size,
                                                  value: pointer.baseAddress!)
            return CTParagraphStyleCreate(&setting, 1)
        }
        // CoreText attribute keys, not AppKit/UIKit ones.
        return NSAttributedString(string: block.text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1),
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style,
        ])
    }
}

/// Word-overlap helpers for comparing OCR output with the rendered text.
enum OCRMatch {
    static func words(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { $0.count > 1 }
    }

    /// Fraction of `expected`'s words that appear in `actual`.
    static func recall(of expected: String, in actual: String) -> Double {
        let wanted = words(expected)
        guard !wanted.isEmpty else { return 1 }
        let found = Set(words(actual))
        return Double(wanted.filter(found.contains).count) / Double(wanted.count)
    }
}
