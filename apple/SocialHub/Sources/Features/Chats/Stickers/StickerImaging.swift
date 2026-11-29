// Sticker preparation on the device (docs/specs/stickers.md "Own packs"): each image is contained
// in a transparent 512 × 512 square and stored as PNG (ImageIO / Core Graphics); animated GIFs
// are kept as they are, with a square first frame as `still`. Also decodes stickers for display:
// first frames, GIF/APNG frames and the Lottie JSON inside a TGS file.
//
// Web counterparts: frontend/src/lib/sticker-convert.ts (prepareOwnSticker, square, readTgs)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import SocialHubKit

enum StickerImaging {
    /// An own sticker from a photo, cut-out or image file: square, 512 px, alpha kept.
    static func prepareOwn(_ data: Data) throws -> PreparedSticker {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let first = orientedFrame(source, max: Stickers.px)
        else { throw StickerError("unsupported_image") }
        let still = try square(first)
        if Stickers.sniff(data) == .gif, Stickers.animatedGif(data) {
            if data.count > Stickers.maxPartBytes { throw StickerError("sticker_too_large") }
            let size = pixelSize(source)
            return PreparedSticker(main: StickerPartData(data: data, width: size.width > 0 ? size.width : Stickers.px,
                                                         height: size.height > 0 ? size.height : Stickers.px),
                                   format: .gif, still: still)
        }
        return PreparedSticker(main: still, format: .png)
    }

    /// The first frame with its EXIF orientation applied, at most `max` pixels on its long side.
    private static func orientedFrame(_ source: CGImageSource, max: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func pixelSize(_ source: CGImageSource) -> (width: Int, height: Int) {
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        return ((props?[kCGImagePropertyPixelWidth] as? Int) ?? 0, (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0)
    }

    /// Draws an image into a transparent square, contained and centred, as PNG.
    static func square(_ image: CGImage, px: Int = Stickers.px) throws -> StickerPartData {
        guard image.width > 0, image.height > 0,
              let context = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw StickerError("unsupported_image") }
        let scale = min(Double(px) / Double(image.width), Double(px) / Double(image.height))
        let w = (Double(image.width) * scale).rounded(), h = (Double(image.height) * scale).rounded()
        context.clear(CGRect(x: 0, y: 0, width: px, height: px))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: ((Double(px) - w) / 2).rounded(), y: ((Double(px) - h) / 2).rounded(), width: w, height: h))
        guard let out = context.makeImage(), let png = png(out) else { throw StickerError("unsupported_image") }
        return StickerPartData(data: png, width: px, height: px)
    }

    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    // MARK: Display

    /// The first frame of a WebP, PNG, APNG or GIF sticker.
    static func firstFrame(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// Whether ImageIO sees more than one frame (animated GIF or APNG).
    static func isAnimated(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 1
    }

    /// The Lottie JSON inside a TGS sticker (gzip), checked for the Telegram shape.
    static func lottieJSON(fromTgs data: Data) -> Data? {
        guard let payload = Stickers.gzipDeflatePayload(data),
              let json = try? (payload as NSData).decompressed(using: .zlib) as Data,
              Stickers.isLottie(json)
        else { return nil }
        return json
    }
}
