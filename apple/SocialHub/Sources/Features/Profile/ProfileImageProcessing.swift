// Profile photos are prepared on this device like post photos before anything is sent: the
// orientation is applied and the picture is drawn into opaque 8-bit sRGB, then encoded as JPEG
// without metadata (no EXIF, GPS or maker notes are carried over: a CGImage is encoded, not the
// source), never upscaled. Profile pictures and backgrounds are cropped first (docs/specs/
// profile-images.md "Crop before upload"; the crop comes from ProfileCropEditor and the kit's
// ProfileCrop.swift): only the pixels inside the crop are drawn and encoded, the rest of the
// chosen picture never leaves this device.
// - `preparePicture(_:crop:)`: the square crop in three sizes (small 160, medium 640, large the
//   crop's side up to 2048 px; "Sizes").
// - `prepareBackground(_:crop:)`: the header-shaped crop as a header (long edge ≤ 2048 px) and a
//   card (≈640 px high).
// - `prepare`: group photos, whole, a ≈480 px thumb and a ≈1280 px large (avatars crop the
//   thumb to a centred square, `ProfileImageLimits.avatarCrop`).
// Sizes and limits come from the kit (ProfileImages.swift, ProfileBackgrounds.swift).
//
// Web counterparts: frontend/src/lib/demo-post-media.ts (prepareProfilePictureCrop, prepareProfilePhoto,
// prepareProfileBackgroundCrop, openCropSource, PROFILE_PHOTO_ACCEPT, openImage, renderFrame)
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

    /// A chosen file is opened in the crop editor only when it is a supported picture of an
    /// accepted size (web `openCropSource` with its check).
    static func validate(_ data: Data) throws {
        _ = try open(data)
    }

    static func suggestFaceCrop(_ data: Data) async -> CropPoint {
        #if DEBUG
        if SignupTestCore.active { return .center }
        #endif
        do {
            let (_, size) = try open(data)
            guard let box = try await PrivatePhotoChecks.shared.face(in: data) else { return .center }
            return ProfileCrop.aroundFace(width: Double(size.width), height: Double(size.height),
                                          normalized: CropRect(x: box.x0, y: box.y0, width: box.width, height: box.height))
        } catch {
            return .center
        }
    }

    private static func open(_ data: Data) throws -> (source: CGImageSource, size: PixelSize) {
        guard data.count <= ProfileImageLimits.maxFileBytes else { throw ProfilePhotoError.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String? else { throw ProfilePhotoError.unreadable }
        guard ProfileImageLimits.accepts(type: type) else { throw ProfilePhotoError.unsupported }
        guard let oriented = PostMediaProcessing.orientedSize(source) else { throw ProfilePhotoError.unreadable }
        return (source, oriented)
    }

    /// The crop `rect` (in oriented pixels of the whole picture) drawn at `size` into opaque
    /// sRGB. The picture is decoded only as large as that size needs.
    static func cropped(_ source: CGImageSource, oriented: PixelSize, rect: CropRect, size: PixelSize) throws -> CGImage {
        let scale = min(1, Double(size.width) / rect.width)
        let edge = Int((Double(max(oriented.width, oriented.height)) * scale).rounded(.up))
        let decoded = try PostMediaProcessing.render(source, maxEdge: max(1, edge))
        let s = Double(decoded.width) / Double(oriented.width)
        let area = CGRect(x: rect.x * s, y: rect.y * s, width: rect.width * s, height: rect.height * s)
            .intersection(CGRect(x: 0, y: 0, width: decoded.width, height: decoded.height))
        guard let cut = decoded.cropping(to: area.integral),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ProfilePhotoError.unreadable
        }
        context.interpolationQuality = .high
        context.draw(cut, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        guard let image = context.makeImage() else { throw ProfilePhotoError.unreadable }
        return image
    }

    /// A profile picture's square crop in its three sizes (docs/specs/profile-images.md "Sizes";
    /// web `prepareProfilePictureCrop`), oriented and re-encoded (metadata dropped).
    static func preparePicture(_ data: Data, crop: CropPoint, strokes: [InkStroke] = []) async throws -> PreparedProfilePicture {
        try await Task.detached(priority: .userInitiated) { try preparePictureNow(data, crop: crop, strokes: strokes) }.value
    }

    static func preparePictureNow(_ data: Data, crop: CropPoint, strokes: [InkStroke] = []) throws -> PreparedProfilePicture {
        let provenance = MediaProvenance.image(data)
        let (source, oriented) = try open(data)
        let rect = ProfileCrop.rect(width: Double(oriented.width), height: Double(oriented.height),
                                    aspect: ProfileCrop.pictureAspect, point: crop)
        let sizes = ProfileCrop.pictureSizes(side: ProfileCrop.croppedSize(rect, longEdge: ProfileImageSize.large.edge).width)
        do {
            let base = try cropped(source, oriented: oriented, rect: rect, size: sizes[.large]!)
            let projected = strokes.map { $0.projected(width: Double(oriented.width), height: Double(oriented.height), crop: rect) }
            let large = projected.isEmpty ? base : try DrawingRendering.flatten(base, width: base.width, height: base.height, strokes: projected)
            func encoded(_ size: ProfileImageSize) throws -> Data {
                let pixels = sizes[size]!
                let image = size == .large ? large : try PostMediaProcessing.scaled(large, maxEdge: max(pixels.width, pixels.height))
                return try PostMediaProcessing.encodeJPEG(image, maxBytes: size.maxBytes)
            }
            var picture = PreparedProfilePicture(small: try encoded(.small), medium: try encoded(.medium), large: try encoded(.large),
                                                 width: large.width, height: large.height)
            picture.aiProvenance = provenance
            return picture
        } catch {
            throw ProfilePhotoError.unreadable
        }
    }

    /// A background's header-shaped crop as its header (long edge ≤ 2048 px) and card (≈640 px
    /// high) sizes (web `prepareProfileBackgroundCrop`).
    static func prepareBackground(_ data: Data, crop: CropPoint, strokes: [InkStroke] = []) async throws -> PreparedBackground {
        try await Task.detached(priority: .userInitiated) { try prepareBackgroundNow(data, crop: crop, strokes: strokes) }.value
    }

    static func prepareBackgroundNow(_ data: Data, crop: CropPoint, strokes: [InkStroke] = []) throws -> PreparedBackground {
        let provenance = MediaProvenance.image(data)
        let (source, oriented) = try open(data)
        let rect = ProfileCrop.rect(width: Double(oriented.width), height: Double(oriented.height),
                                    aspect: ProfileCrop.headerAspect, point: crop)
        let sizes = ProfileCrop.backgroundSizes(rect)
        do {
            let base = try cropped(source, oriented: oriented, rect: rect, size: sizes.header)
            let projected = strokes.map { $0.projected(width: Double(oriented.width), height: Double(oriented.height), crop: rect) }
            let header = projected.isEmpty ? base : try DrawingRendering.flatten(base, width: base.width, height: base.height, strokes: projected)
            let card = try PostMediaProcessing.scaled(header, maxEdge: max(sizes.card.width, sizes.card.height))
            var picture = PreparedBackground(
                card: try PostMediaProcessing.encodeJPEG(card, maxBytes: ProfileBackgrounds.cardMaxBytes),
                header: try PostMediaProcessing.encodeJPEG(header, maxBytes: ProfileBackgrounds.headerMaxBytes),
                width: header.width, height: header.height)
            picture.aiProvenance = provenance
            return picture
        } catch {
            throw ProfilePhotoError.unreadable
        }
    }

    static func prepareContact(_ data: Data, shape: CropShape, crop: CropPoint, strokes: [InkStroke] = []) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let (source, oriented) = try open(data)
            let rect = ProfileCrop.rect(width: Double(oriented.width), height: Double(oriented.height),
                                        aspect: shape.aspect, point: crop)
            let size = ProfileCrop.croppedSize(rect, longEdge: 1024)
            let base = try cropped(source, oriented: oriented, rect: rect, size: size)
            let projected = strokes.map { $0.projected(width: Double(oriented.width), height: Double(oriented.height), crop: rect) }
            let image = projected.isEmpty ? base : try DrawingRendering.flatten(base, width: base.width, height: base.height, strokes: projected)
            return try PostMediaProcessing.encodeJPEG(image, maxBytes: ProfileImageSize.large.maxBytes)
        }.value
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
