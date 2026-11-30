import SwiftUI

#if os(iOS)
import UIKit
typealias PlatformImage = UIImage
#else
import AppKit
typealias PlatformImage = NSImage
#endif

extension Image {
    /// Build an image from encoded image data (JPEG/PNG/HEIC); nil if undecodable.
    init?(data: Data) {
        guard let image = PlatformImage(data: data) else { return nil }
        #if os(iOS)
        self.init(uiImage: image)
        #else
        self.init(nsImage: image)
        #endif
    }
}

extension PlatformImage {
    /// JPEG data suitable for storing in `StoryPage.imageData`.
    func jpegDataForStorage(quality: CGFloat = 0.8) -> Data? {
        #if os(iOS)
        return jpegData(compressionQuality: quality)
        #else
        guard let tiff = tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
        #endif
    }
}
