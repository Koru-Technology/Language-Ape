import CoreGraphics
import CoreTransferable
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Image work for captured pages, kept off the main actor.
nonisolated enum PageImageProcessing {
    static let maxPixelDimension = 3000

    /// Decode any image data, apply its EXIF orientation, downscale so the long side is at most
    /// `maxPixelDimension`, and re-encode as JPEG for `StoryPage.imageData`.
    @concurrent
    static func pageJPEG(from data: Data) async -> Data? {
        guard let image = cgImage(from: data, maxPixelSize: maxPixelDimension) else { return nil }
        return jpegData(from: image)
    }

    /// Small orientation-corrected preview for the review screen.
    @concurrent
    static func thumbnail(from data: Data, maxPixelSize: Int = 480) async -> CGImage? {
        cgImage(from: data, maxPixelSize: maxPixelSize)
    }

    static func cgImage(from data: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func jpegData(from image: CGImage, quality: Double = 0.85) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// Normalize a batch of raw image data, dropping anything that can't be decoded.
    static func pages(from raw: [Data]) async -> [Data] {
        var result: [Data] = []
        for data in raw {
            if let page = await pageJPEG(from: data) { result.append(page) }
        }
        return result
    }
}

/// An image dropped or pasted from another app or from Finder.
nonisolated struct ImportedImage: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { ImportedImage(data: $0) }
        FileRepresentation(importedContentType: .image) { received in
            ImportedImage(data: try Data(contentsOf: received.file))
        }
    }
}

/// Pages waiting for review: captured images to OCR, or text from a PDF, EPUB or article.
struct ImportRequest: Identifiable {
    let id = UUID()
    let pages: [ImportedPage]
    /// The source's own title (a book's or article's), suggested for a new story.
    var suggestedTitle: String? = nil
    let appendingTo: Story?

    init(images: [Data], appendingTo: Story?) {
        self.pages = images.map(ImportedPage.image)
        self.appendingTo = appendingTo
    }

    init(document: ImportedDocument, appendingTo: Story?) {
        self.pages = document.pages
        self.suggestedTitle = document.title
        self.appendingTo = appendingTo
    }
}

extension View {
    /// Present `ImportReviewView` for a pending import request.
    func importReviewSheet(_ request: Binding<ImportRequest?>) -> some View {
        sheet(item: request) { request in
            ImportReviewView(sources: request.pages, suggestedTitle: request.suggestedTitle,
                             appendingTo: request.appendingTo)
                #if os(macOS)
                .frame(minWidth: 640, minHeight: 520)
                #endif
        }
    }
}
