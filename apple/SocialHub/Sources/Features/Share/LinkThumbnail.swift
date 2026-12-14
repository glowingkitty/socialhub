// A link card's picture (docs/specs/share-extension.md "Link previews"): a JPEG of at most
// 160 × 160 pixels and 8 KB, base64, the size every receiving client accepts (core
// `link_preview::attached_to`). Made on this device from the picture the sharing app gave or the
// page's image, so receivers never fetch anything. Compiled into the app and the Share Extension.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum LinkThumbnail {
    static let maxPixels = 160
    static let maxBytes = 8 * 1024

    /// From image file data (JPEG, PNG, HEIC, WebP …).
    static func make(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary) else { return nil }
        return make(image)
    }

    /// From a decoded picture: scaled to fit 160 px, flattened on white (JPEG has no alpha).
    static func make(_ image: CGImage) -> String? {
        let scale = min(1, Double(maxPixels) / Double(max(image.width, image.height, 1)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let flat = context.makeImage() else { return nil }
        for quality in [0.7, 0.5, 0.3, 0.15] {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, flat, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            if data.length <= maxBytes { return (data as Data).base64EncodedString() }
        }
        return nil
    }
}
