// Profile photos are prepared on this device like post photos before anything is sent: the
// orientation is applied and the picture is drawn into opaque 8-bit sRGB, then encoded as JPEG
// without metadata (no EXIF, GPS or maker notes are carried over: a CGImage is encoded, not the
// source) in two sizes, a ≈480 px thumb (avatars) and a ≈1280 px large (the check and big
// views), never upscaled. The aspect ratio is kept: avatars crop the thumb to a centred square
// (`ProfileImageLimits.avatarCrop`), and the check sees the whole picture, so an off-centre face
// is never cut away here. Sizes and limits come from the kit (ProfileImages.swift).
//
// Web counterparts: frontend/src/lib/demo-post-media.ts (prepareProfilePhoto, PROFILE_PHOTO_ACCEPT,
// openImage, renderFrame)
import CoreGraphics
import Foundation
import ImageIO
import SocialHubKit

enum ProfileImageProcessing {
    /// Thumb and large JPEG of a chosen photo (runs off the main thread).
    static func prepare(_ data: Data) async throws -> PreparedProfilePhoto {
        try await Task.detached(priority: .userInitiated) { try prepareNow(data) }.value
    }

    static func prepareNow(_ data: Data) throws -> PreparedProfilePhoto {
        guard data.count <= ProfileImageLimits.maxFileBytes else { throw ProfilePhotoError.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String? else { throw ProfilePhotoError.unreadable }
        guard ProfileImageLimits.accepts(type: type) else { throw ProfilePhotoError.unsupported }
        guard let oriented = PostMediaProcessing.orientedSize(source) else { throw ProfilePhotoError.unreadable }
        let sizes = ProfileImageLimits.sizes(width: oriented.width, height: oriented.height)
        do {
            let large = try PostMediaProcessing.render(source, maxEdge: max(sizes.large.width, sizes.large.height))
            let thumb = try PostMediaProcessing.render(source, maxEdge: max(sizes.thumb.width, sizes.thumb.height))
            return PreparedProfilePhoto(
                thumb: try PostMediaProcessing.encodeJPEG(thumb, maxBytes: ProfileImageLimits.thumbMaxBytes),
                large: try PostMediaProcessing.encodeJPEG(large, maxBytes: ProfileImageLimits.largeMaxBytes),
                width: large.width, height: large.height)
        } catch {
            throw ProfilePhotoError.unreadable
        }
    }

    /// A stored thumb decoded at most `pixels` wide and cropped to the centred square (avatars).
    static func avatar(_ data: Data, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, pixels * 2),
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let crop = ProfileImageLimits.avatarCrop(width: image.width, height: image.height)
        return image.cropping(to: CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height)) ?? image
    }
}
