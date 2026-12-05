// Profile photos are prepared on this device like post photos before anything is sent: the
// orientation is applied and the picture is drawn into opaque 8-bit sRGB, then encoded as JPEG
// without metadata (no EXIF, GPS or maker notes are carried over: a CGImage is encoded, not the
// source), never upscaled: profile pictures in three sizes (`preparePicture`: small ≈160,
// medium ≈640, large ≈2048 px; docs/specs/profile-images.md "Sizes"), group photos in two
// (`prepare`: a ≈480 px thumb and a ≈1280 px large). The aspect ratio is kept: avatars crop the thumb to a centred square
// (`ProfileImageLimits.avatarCrop`), and the check sees the whole picture, so an off-centre face
// is never cut away here. Sizes and limits come from the kit (ProfileImages.swift).
// Profile backgrounds are prepared the same way in a ≈640 px card and a ≈2048 px header size,
// the WHOLE picture each time; their crops are stored separately (ProfileBackgrounds.swift).
//
// Web counterparts: frontend/src/lib/demo-post-media.ts (prepareProfilePicture, prepareProfilePhoto,
// prepareProfileBackground, PROFILE_PHOTO_ACCEPT, openImage, renderFrame)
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

    /// Card and header JPEG of a chosen background (runs off the main thread).
    /// A profile picture in its three sizes (docs/specs/profile-images.md "Sizes"; web
    /// `prepareProfilePicture`): small ≈160 and medium ≈640 px by the short edge, large ≈2048 px
    /// by the long edge, oriented and re-encoded (metadata dropped). Group photos use `prepare`.
    static func preparePicture(_ data: Data) async throws -> PreparedProfilePicture {
        try await Task.detached(priority: .userInitiated) { try preparePictureNow(data) }.value
    }

    static func preparePictureNow(_ data: Data) throws -> PreparedProfilePicture {
        guard data.count <= ProfileImageLimits.maxFileBytes else { throw ProfilePhotoError.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String? else { throw ProfilePhotoError.unreadable }
        guard ProfileImageLimits.accepts(type: type) else { throw ProfilePhotoError.unsupported }
        guard let oriented = PostMediaProcessing.orientedSize(source) else { throw ProfilePhotoError.unreadable }
        do {
            func encoded(_ size: ProfileImageSize) throws -> (data: Data, width: Int, height: Int) {
                let pixels = ProfileImageLimits.pictureSize(width: oriented.width, height: oriented.height, size: size)
                let image = try PostMediaProcessing.render(source, maxEdge: max(pixels.width, pixels.height))
                return (try PostMediaProcessing.encodeJPEG(image, maxBytes: size.maxBytes), image.width, image.height)
            }
            let large = try encoded(.large)
            return PreparedProfilePicture(small: try encoded(.small).data, medium: try encoded(.medium).data,
                                          large: large.data, width: large.width, height: large.height)
        } catch {
            throw ProfilePhotoError.unreadable
        }
    }

    static func prepareBackground(_ data: Data) async throws -> PreparedBackground {
        try await Task.detached(priority: .userInitiated) { try prepareBackgroundNow(data) }.value
    }

    static func prepareBackgroundNow(_ data: Data) throws -> PreparedBackground {
        guard data.count <= ProfileImageLimits.maxFileBytes else { throw ProfilePhotoError.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String? else { throw ProfilePhotoError.unreadable }
        guard ProfileImageLimits.accepts(type: type) else { throw ProfilePhotoError.unsupported }
        guard let oriented = PostMediaProcessing.orientedSize(source) else { throw ProfilePhotoError.unreadable }
        let sizes = ProfileBackgrounds.sizes(width: oriented.width, height: oriented.height)
        do {
            let header = try PostMediaProcessing.render(source, maxEdge: max(sizes.header.width, sizes.header.height))
            let card = try PostMediaProcessing.render(source, maxEdge: max(sizes.card.width, sizes.card.height))
            return PreparedBackground(
                card: try PostMediaProcessing.encodeJPEG(card, maxBytes: ProfileBackgrounds.cardMaxBytes),
                header: try PostMediaProcessing.encodeJPEG(header, maxBytes: ProfileBackgrounds.headerMaxBytes),
                width: header.width, height: header.height)
        } catch {
            throw ProfilePhotoError.unreadable
        }
    }

    /// A stored picture decoded whole (orientation applied), at most `pixels` on its long edge
    /// (backgrounds: the crop decides what shows, so nothing is cut away here).
    static func whole(_ data: Data, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, pixels),
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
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
