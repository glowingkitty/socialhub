// Draws photo edits (SocialHubKit/PhotoEdit.swift) with Core Image, on this device only.
// - Geometry: the kit's matrix (quarter turns, straighten with just enough enlargement to cover
//   the frame, the crop) in Core Image's y-up space; large reductions go through a Lanczos scale
//   first (the web draws with high-quality smoothing). Edges are clamped, so no empty corners.
// - Colour: the adjustments as one colour matrix, a clamp, then the filter's colour matrix and a
//   clamp, mixed in by strength with a dissolve. The working space is non-linear sRGB, so the
//   numbers are the web's per-byte arithmetic (frontend/src/lib/photo-edit.ts `editPixel`).
// The edited photo is a lossless PNG at the crop's own resolution (at most the full post size);
// the post pipeline (PostMediaProcessing.photo) then makes its three sizes from it, drops all
// metadata and encodes it with the usual type and quality. The AI check runs on that result.
//
// Web counterparts: frontend/src/lib/photo-edit-canvas.ts, frontend/src/lib/composer-photo-edit.ts
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import SocialHubKit
import UniformTypeIdentifiers

/// A decoded photo with its orientation applied (origin at 0, 0).
struct OpenPhoto: @unchecked Sendable {
    let image: CIImage
    let width: Double
    let height: Double
}

enum PhotoEditRenderer {
    /// Non-linear sRGB working space: colour matrices act on the same values as the web's bytes.
    static let context: CIContext = {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CIContext(options: [.workingColorSpace: space, .outputColorSpace: space, .cacheIntermediates: false])
    }()

    static var sRGB: CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB() }

    /// Decode with the orientation applied (web `openPhoto`).
    static func open(_ data: Data) throws -> OpenPhoto {
        guard let decoded = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            throw PhotoEditError.unreadable
        }
        let extent = decoded.extent
        guard extent.width > 0, extent.height > 0, extent.width.isFinite, extent.height.isFinite else { throw PhotoEditError.unreadable }
        let image = decoded.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        return OpenPhoto(image: image, width: extent.width, height: extent.height)
    }

    /// A smaller copy for live previews, rendered once (the edit's shares and angles do not depend on size).
    static func downscale(_ photo: OpenPhoto, maxEdge: Double) -> OpenPhoto {
        let fit = min(1, maxEdge / max(photo.width, photo.height))
        guard fit < 1 else { return photo }
        let width = max(1, (photo.width * fit).rounded()), height = max(1, (photo.height * fit).rounded())
        let scaled = lanczos(photo.image, scale: fit, aspect: (width / height) / (photo.width / photo.height))
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        guard let cg = context.createCGImage(scaled.cropped(to: rect), from: rect, format: .RGBA8, colorSpace: sRGB) else { return photo }
        return OpenPhoto(image: CIImage(cgImage: cg), width: width, height: height)
    }

    private static func lanczos(_ image: CIImage, scale: Double, aspect: Double = 1) -> CIImage {
        guard let filter = CIFilter(name: "CILanczosScaleTransform") else {
            return image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        filter.setValue(image.clampedToExtent().cropped(to: image.extent), forKey: kCIInputImageKey)
        filter.setValue(scale, forKey: kCIInputScaleKey)
        filter.setValue(aspect, forKey: kCIInputAspectRatioKey)
        return filter.outputImage ?? image
    }

    private static func colorMatrix(_ image: CIImage, _ affine: ColorAffine) -> CIImage {
        let m = affine.m, bias = affine.bias
        let vectors: [String: Any] = [
            "inputRVector": CIVector(x: m[0][0], y: m[0][1], z: m[0][2], w: 0),
            "inputGVector": CIVector(x: m[1][0], y: m[1][1], z: m[1][2], w: 0),
            "inputBVector": CIVector(x: m[2][0], y: m[2][1], z: m[2][2], w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: bias[0] / 255, y: bias[1] / 255, z: bias[2] / 255, w: 0),
        ]
        return clamp(image.applyingFilter("CIColorMatrix", parameters: vectors))
    }

    private static func clamp(_ image: CIImage) -> CIImage {
        image.applyingFilter("CIColorClamp", parameters: [
            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1),
        ])
    }

    static func project(_ strokes: [InkStroke], photo: OpenPhoto, edit: PhotoEdit, maxEdge: Double, inverse: Bool = false) -> [InkStroke] {
        let geometry = edit.geometry(width: photo.width, height: photo.height, maxEdge: maxEdge)
        let m = geometry.matrix
        let transform = CGAffineTransform(a: m.a, b: m.b, c: m.c, d: m.d, tx: m.e, ty: m.f)
        let mapping = inverse ? transform.inverted() : transform
        let source = CGSize(width: photo.width, height: photo.height)
        let result = CGSize(width: geometry.width, height: geometry.height)
        let (from, to) = inverse ? (result, source) : (source, result)
        let scale = hypot(mapping.a, mapping.b) * min(from.width, from.height) / min(to.width, to.height)
        return strokes.map { stroke in
            InkStroke(color: stroke.color, width: stroke.width * scale, points: stroke.points.map {
                let p = CGPoint(x: $0.x * from.width, y: $0.y * from.height).applying(mapping)
                return InkPoint(x: p.x / to.width, y: p.y / to.height)
            })
        }
    }

    static func vectors(_ original: Data, edit: PhotoEdit, base: DrawingVectors? = nil) throws -> DrawingVectors? {
        let strokes = (base?.strokes ?? []) + (edit.strokes ?? [])
        guard !strokes.isEmpty else { return nil }
        return try DrawingVectors(strokes: project(strokes, photo: open(original), edit: edit, maxEdge: Double(PostImageVariant.full.maxEdge)))
    }

    /// `edit` of `photo` at most `maxEdge` long (web `drawEdit`).
    static func render(_ photo: OpenPhoto, edit: PhotoEdit, maxEdge: Double = Double(PostImageVariant.full.maxEdge)) throws -> CGImage {
        let geometry = edit.geometry(width: photo.width, height: photo.height, maxEdge: maxEdge)
        var source = photo.image
        var matrix = geometry.ciMatrix(sourceHeight: photo.height)
        // A large reduction first goes through Lanczos (smooth, like the web's high-quality drawImage).
        let reduction = sqrt(abs(matrix.determinant))
        if reduction < 0.5 {
            source = lanczos(source, scale: reduction)
            matrix = matrix.multiplied(by: .scale(1 / reduction, 1 / reduction))
        }
        let transform = CGAffineTransform(a: matrix.a, b: matrix.b, c: matrix.c, d: matrix.d, tx: matrix.e, ty: matrix.f)
        var output = source.clampedToExtent().transformed(by: transform)
        if let adjust = edit.adjustmentAffine { output = colorMatrix(output, adjust) }
        if let filter = edit.filter, edit.filterMix > 0 {
            let filtered = colorMatrix(output, PhotoEdit.filterAffine(filter))
            output = output.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: filtered,
                kCIInputTimeKey: edit.filterMix,
            ])
        }
        let rect = CGRect(x: 0, y: 0, width: geometry.width, height: geometry.height)
        guard let image = context.createCGImage(output.cropped(to: rect), from: rect, format: .RGBA8, colorSpace: sRGB) else {
            throw PhotoEditError.failed
        }
        guard let strokes = edit.strokes, !strokes.isEmpty else { return image }
        return try DrawingRendering.flatten(image, width: geometry.width, height: geometry.height,
                                            strokes: project(strokes, photo: photo, edit: edit, maxEdge: maxEdge))
    }

    /// The edited photo as a lossless PNG for the post pipeline (web `exportEdit`).
    static func export(_ original: Data, edit: PhotoEdit) throws -> Data {
        let photo = try open(original)
        let image = try render(photo, edit: edit)
        return try DrawingRendering.png(image)
    }

    /// The attachment `edit` makes from `original` (nil: the original again), prepared exactly like
    /// a newly attached photo under a new id, so its upload and its AI check start afresh.
    static func prepare(_ original: Data, edit: PhotoEdit?, id: String, files: PostDraftFiles) throws -> PreparedPostMedia {
        guard let edit, !edit.isOriginal else { return try PostMediaProcessing.photo(original, id: id, files: files) }
        var prepared = try PostMediaProcessing.photo(try export(original, edit: edit), id: id, files: files)
        prepared.drawing = try vectors(original, edit: edit)
        return prepared
    }
}

enum PhotoEditError: LocalizedError {
    case unreadable, failed

    var errorDescription: String? {
        switch self {
        case .unreadable: return "This photo couldn’t be opened for editing."
        case .failed: return "Couldn’t save the edited photo."
        }
    }
}
