// Crop before upload (docs/specs/profile-images.md "Crop before upload", owner request of
// 5 Dec 2026): a profile picture is cut to a square, a background to the profile header's wide
// shape, and only those pixels are prepared, checked and uploaded. What is outside the crop
// stays on this device and is discarded.
//
// A crop is the same `CropPoint` the backgrounds always used: the picture covers a frame of the
// shape's aspect, zoomed by `zoom` (1…4) and placed at `x`, `y` (0…1) of the remaining room.
// `ProfileCrop.rect` turns it into the pixel rectangle the frame shows; the editor
// (ProfileCropViews.swift) lays the whole picture out around that frame with `layout`.
//
// Web counterparts: frontend/src/lib/profile-crop.ts (cropRect, cropLayout, croppedSize,
// isWholePicture, HEADER_ASPECT, HEADER_CURVE), frontend/src/lib/demo-post-media.ts
// (prepareProfilePictureCrop, prepareProfileBackgroundCrop), frontend/src/lib/use-cropped-image.ts.
import Foundation

/// A rectangle in picture pixels (or points), unrounded.
public struct CropRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    /// Rounded to whole pixels (for comparisons and CGImage cropping).
    public var rounded: PixelRect {
        PixelRect(x: Int(x.rounded()), y: Int(y.rounded()), width: max(1, Int(width.rounded())), height: max(1, Int(height.rounded())))
    }
}

/// The two crop shapes: a profile picture's square (the avatar shows the circle inside it) and
/// a background's header frame (with the header's curved bottom edge).
public enum CropShape: String, CaseIterable, Sendable {
    case picture, header

    public var aspect: Double { self == .picture ? ProfileCrop.pictureAspect : ProfileCrop.headerAspect }
}

public enum ProfileCrop {
    /// The profile picture's crop: a square.
    public static let pictureAspect = 1.0
    /// The background's crop: the phone profile's visible header (390 × 247; web
    /// `HEADER_ASPECT`, `ProfileHeaderCircle.editorAspect`). Wider headers show its middle.
    public static let headerAspect = ProfileHeaderCircle.editorAspect
    /// The header's curved bottom edge inside that frame, relative to the frame's size (web
    /// `HEADER_CURVE`, CSS `ellipse(75.3% 118.8% at 50% -18.8%)`).
    public static let headerCurve = (rx: 0.753, ry: 1.188, cx: 0.5, cy: -0.188)

    /// The part of a `width`×`height` picture a frame of `aspect` shows at `point`: the largest
    /// rectangle of that aspect ("cover"), divided by the zoom, at `x`, `y` of the remaining room.
    public static func rect(width: Double, height: Double, aspect: Double, point: CropPoint) -> CropRect {
        let p = CropPoint(x: min(1, max(0, point.x)), y: min(1, max(0, point.y)),
                          zoom: min(CropPoint.maxZoom, max(1, point.zoom)))
        let coverWidth = min(width, height * aspect)
        let coverHeight = coverWidth / aspect
        let w = coverWidth / p.zoom
        let h = coverHeight / p.zoom
        return CropRect(x: (width - w) * p.x, y: (height - h) * p.y, width: w, height: h)
    }

    public static func viewport(width: Double, height: Double, aspect: Double, point: CropPoint) -> PhotoCrop {
        let r = rect(width: width, height: height, aspect: aspect, point: point)
        return PhotoCrop(x: r.x / width, y: r.y / height, width: r.width / width, height: r.height / height)
    }

    public static func point(for crop: PhotoCrop, previous: CropPoint) -> CropPoint {
        let x = 1 - crop.width > 1e-8 ? min(1, max(0, crop.x / (1 - crop.width))) : previous.x
        let y = 1 - crop.height > 1e-8 ? min(1, max(0, crop.y / (1 - crop.height))) : previous.y
        return CropPoint(x: x, y: y, zoom: 1 / max(crop.width, crop.height))
    }

    /// The same single-face framing as the browser editor. The detector box is normalized.
    public static func aroundFace(width: Double, height: Double, normalized box: CropRect) -> CropPoint {
        let edge = min(width, height)
        let boxSize = max(box.width * width, box.height * height)
        let zoom = min(CropPoint.maxZoom, max(1, edge / (2 * boxSize)))
        let side = edge / zoom
        func position(_ center: Double, _ size: Double) -> Double {
            size > side ? (center - side / 2) / (size - side) : 0.5
        }
        return CropPoint(x: position((box.x + box.width / 2) * width, width),
                         y: position((box.y + box.height / 2) * height, height), zoom: zoom).cleaned
    }

    /// True when the whole picture already is the crop (its aspect, centred, unzoomed): nothing to cut.
    public static func isWhole(width: Double, height: Double, aspect: Double, point: CropPoint) -> Bool {
        let r = rect(width: width, height: height, aspect: aspect, point: point)
        return r.width >= width - 1 && r.height >= height - 1
    }

    /// Output size of a crop, its long edge at most `longEdge` (never upscaled).
    public static func croppedSize(_ r: CropRect, longEdge: Int) -> PixelSize {
        let scale = min(1, Double(longEdge) / max(r.width, r.height))
        return PixelSize(width: max(1, Int((r.width * scale).rounded())), height: max(1, Int((r.height * scale).rounded())))
    }

    /// The three square sizes of a picture crop with side `side` (web `prepareProfilePictureCrop`).
    public static func pictureSizes(side: Int) -> [ProfileImageSize: PixelSize] {
        Dictionary(uniqueKeysWithValues: ProfileImageSize.allCases.map { ($0, ProfileImageLimits.pictureSize(width: side, height: side, size: $0)) })
    }

    /// Header (long edge ≤ 2048) and card (≈1024 high) sizes of a background crop (web
    /// `prepareProfileBackgroundCrop`).
    public static func backgroundSizes(_ r: CropRect) -> (card: PixelSize, header: PixelSize) {
        (croppedSize(r, longEdge: Int((Double(ProfileBackgrounds.cardEdge) * headerAspect).rounded())),
         croppedSize(r, longEdge: ProfileBackgrounds.headerEdge))
    }

    /// Where the whole picture sits around an editor frame of `frame` size for `point`: its
    /// drawn rect relative to the frame's top-left, and how far it can travel per axis.
    public static func layout(natural: (width: Double, height: Double), frame: (width: Double, height: Double),
                              point: CropPoint) -> (image: CropRect, travel: (x: Double, y: Double)) {
        let r = rect(width: natural.width, height: natural.height, aspect: frame.width / frame.height, point: point)
        let scale = frame.width / r.width
        return (CropRect(x: -r.x * scale, y: -r.y * scale, width: natural.width * scale, height: natural.height * scale),
                ((natural.width - r.width) * scale, (natural.height - r.height) * scale))
    }

    /// Dragged by (dx, dy) points in the editor: the picture follows the finger (web `moveBy`).
    public static func moved(_ point: CropPoint, dx: Double, dy: Double, natural: (width: Double, height: Double),
                             frame: (width: Double, height: Double)) -> CropPoint {
        let t = layout(natural: natural, frame: frame, point: point).travel
        var next = point
        if t.x > 0.5 { next.x = point.x - dx / t.x }
        if t.y > 0.5 { next.y = point.y - dy / t.y }
        return next.cleaned
    }

    /// The largest frame of `aspect` inside a stage, with a margin of `pad` (share of each side).
    public static func frame(in stage: (width: Double, height: Double), aspect: Double, pad: Double = 0.08) -> CropRect {
        let roomW = stage.width * (1 - 2 * pad), roomH = stage.height * (1 - 2 * pad)
        let w = max(0, min(roomW, roomH * aspect))
        let h = w / aspect
        return CropRect(x: (stage.width - w) / 2, y: (stage.height - h) / 2, width: w, height: h)
    }

    /// What full screen shows of a stored picture (web `useCroppedImage`): pictures and
    /// backgrounds saved since 5 Dec 2026 are the crop already (nil: show it as it is); an older
    /// one stored whole is cut to the crop the header (`crop.header` at the header aspect) or the
    /// circle (the centred square) shows.
    public static func displayRect(width: Double, height: Double, shape: CropShape, point: CropPoint = .center) -> CropRect? {
        isWhole(width: width, height: height, aspect: shape.aspect, point: point)
            ? nil : rect(width: width, height: height, aspect: shape.aspect, point: point)
    }

    /// `{"x":0.5,"y":0.5,"zoom":1}` like the web's `JSON.stringify` of a crop (preview actions).
    public static func describe(_ point: CropPoint) -> String {
        func number(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
        let p = point.cleaned
        return "{\"x\":\(number(p.x)),\"y\":\(number(p.y)),\"zoom\":\(number(p.zoom))}" // i18n-ignore: serialized crop coordinates
    }

    // Copy shared with the web editor (ProfileCropEditor, pickers).
    public static func label(_ shape: CropShape, kind: ProfileImageKind) -> String {
        if shape == .picture {
            return kind == .private ? L10n.Profile.cropPrivatePhoto : L10n.Profile.cropPublicPhoto
        }
        return kind == .private ? L10n.Profile.cropPrivateBackground : L10n.Profile.cropPublicBackground
    }
    public static func zoomLabel(_ shape: CropShape, kind: ProfileImageKind) -> String { L10n.Profile.a11yZoomOf(label: label(shape, kind: kind)) }
    public static var hint: String { L10n.Profile.cropHint }
    public static var pictureStatus: String { L10n.Profile.cropPictureStatus }
    public static var backgroundStatus: String { L10n.Profile.cropBackgroundStatus }
}
