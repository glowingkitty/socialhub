// Photo edits on this device, before a post's media pipeline (composer media preview, owner
// request 29 Nov 2026). Pure math only, so it is unit-testable without Core Image:
// - geometry: quarter turns, a straighten angle (±45°) and a crop rectangle in the turned frame,
//   combined into one affine matrix from source pixels to output pixels (canvas order, y down;
//   `ciMatrix` turns it into Core Image's y-up space);
// - colour: brightness, contrast, saturation and warmth, then one preset filter mixed in by
//   strength. Every step is affine on 0…255 RGB, so the app hands Core Image two colour matrices
//   (`adjustmentAffine`, `filterAffine`), each followed by a clamp, and a dissolve by strength;
//   `editPixel` is the same arithmetic per pixel for tests.
// The app draws with these in PhotoEditRenderer.swift (Core Image, sRGB working space).
//
// Web counterparts: frontend/src/lib/photo-edit.ts (the same names and numbers),
// frontend/src/lib/photo-edit-canvas.ts.
import Foundation

public enum PhotoAspect: String, Codable, CaseIterable, Sendable {
    case free
    case square
    case fourFive = "4:5"
    case sixteenNine = "16:9"

    public var label: String {
        switch self {
        case .free: return L10n.Composer.photoAspectFree
        case .square: return L10n.Composer.photoAspectSquare
        case .fourFive: return L10n.Composer.photoAspect45
        case .sixteenNine: return L10n.Composer.photoAspect169
        }
    }

    /// Width / height (nil: Free).
    public var ratio: Double? {
        switch self {
        case .free: return nil
        case .square: return 1
        case .fourFive: return 4.0 / 5.0
        case .sixteenNine: return 16.0 / 9.0
        }
    }
}

public enum PhotoFilter: String, Codable, CaseIterable, Sendable {
    case vivid, warm, cool, faded, mono, vintage

    public var label: String {
        switch self {
        case .vivid: L10n.Composer.photoFilterVivid
        case .warm: L10n.Composer.photoFilterWarm
        case .cool: L10n.Composer.photoFilterCool
        case .faded: L10n.Composer.photoFilterFaded
        case .mono: L10n.Composer.photoFilterMono
        case .vintage: L10n.Composer.photoFilterVintage
        }
    }
}

/// The four sliders of the Adjust tab (web `ADJUSTMENTS`).
public enum PhotoAdjustment: String, CaseIterable, Sendable {
    case brightness, contrast, saturation, warmth

    public var label: String {
        switch self {
        case .brightness: L10n.Composer.photoBrightness
        case .contrast: L10n.Composer.photoContrast
        case .saturation: L10n.Composer.photoSaturation
        case .warmth: L10n.Composer.photoWarmth
        }
    }
}

/// A crop in the turned frame, as shares of its width and height (0…1).
public struct PhotoCrop: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public static let full = PhotoCrop(x: 0, y: 0, width: 1, height: 1)
}

public enum PhotoCorner: String, CaseIterable, Sendable { case nw, ne, sw, se }

/// A 2D affine matrix in canvas order: x' = a·x + c·y + e, y' = b·x + d·y + f
/// (the same order as CGAffineTransform(a, b, c, d, tx, ty)).
public struct PhotoMatrix: Hashable, Sendable {
    public var a: Double, b: Double, c: Double, d: Double, e: Double, f: Double

    public init(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ e: Double, _ f: Double) {
        self.a = a; self.b = b; self.c = c; self.d = d; self.e = e; self.f = f
    }

    public static let identity = PhotoMatrix(1, 0, 0, 1, 0, 0)
    public static func translate(_ x: Double, _ y: Double) -> PhotoMatrix { PhotoMatrix(1, 0, 0, 1, x, y) }
    public static func scale(_ x: Double, _ y: Double) -> PhotoMatrix { PhotoMatrix(x, 0, 0, y, 0, 0) }
    public static func rotate(_ degrees: Double) -> PhotoMatrix {
        let angle = degrees * .pi / 180
        return PhotoMatrix(cos(angle), sin(angle), -sin(angle), cos(angle), 0, 0)
    }

    /// `self` after `other` (web `multiply(self, other)`): applies `other` first.
    public func multiplied(by other: PhotoMatrix) -> PhotoMatrix {
        PhotoMatrix(a * other.a + c * other.b, b * other.a + d * other.b,
                    a * other.c + c * other.d, b * other.c + d * other.d,
                    a * other.e + c * other.f + e, b * other.e + d * other.f + f)
    }

    public func apply(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        (a * x + c * y + e, b * x + d * y + f)
    }

    public var determinant: Double { a * d - b * c }
}

/// Where an edit's output comes from: its pixel size and the matrix that draws the source into it.
public struct PhotoEditGeometry: Hashable, Sendable {
    public var width: Int
    public var height: Int
    /// Source pixels → output pixels, y down (web `editGeometry().matrix`).
    public var matrix: PhotoMatrix
    public var frameWidth: Double
    public var frameHeight: Double

    /// The same mapping in Core Image's y-up space (origin bottom left) for a source of this height.
    public func ciMatrix(sourceHeight: Double) -> PhotoMatrix {
        let flipOut = PhotoMatrix(1, 0, 0, -1, 0, Double(height))
        let flipIn = PhotoMatrix(1, 0, 0, -1, 0, sourceHeight)
        return flipOut.multiplied(by: matrix).multiplied(by: flipIn)
    }
}

/// An affine colour step on 0…255 RGB: out = m · rgb + bias.
public struct ColorAffine: Hashable, Sendable {
    /// Rows: red, green, blue.
    public var m: [[Double]]
    public var bias: [Double]

    public init(m: [[Double]], bias: [Double]) {
        self.m = m
        self.bias = bias
    }

    public static let identity = ColorAffine(m: [[1, 0, 0], [0, 1, 0], [0, 0, 1]], bias: [0, 0, 0])
    public static func shift(_ r: Double, _ g: Double, _ b: Double) -> ColorAffine {
        ColorAffine(m: identity.m, bias: [r, g, b])
    }
    /// (x − 128) · factor + 128.
    public static func contrast(_ factor: Double) -> ColorAffine {
        ColorAffine(m: [[factor, 0, 0], [0, factor, 0], [0, 0, factor]], bias: Array(repeating: 128 * (1 - factor), count: 3))
    }
    /// l + (x − l) · amount, l the Rec. 709 luma.
    public static func saturate(_ amount: Double) -> ColorAffine {
        let luma = PhotoEdit.lumaWeights
        let rest = 1 - amount
        return ColorAffine(m: (0..<3).map { row in (0..<3).map { column in (row == column ? amount : 0) + rest * luma[column] } },
                           bias: [0, 0, 0])
    }

    /// `next` applied after `self`.
    public func then(_ next: ColorAffine) -> ColorAffine {
        let product = (0..<3).map { row in (0..<3).map { column in (0..<3).reduce(0) { $0 + next.m[row][$1] * m[$1][column] } } }
        let shifted = (0..<3).map { row in (0..<3).reduce(next.bias[row]) { $0 + next.m[row][$1] * bias[$1] } }
        return ColorAffine(m: product, bias: shifted)
    }

    public func apply(_ rgb: [Double]) -> [Double] {
        (0..<3).map { row in bias[row] + m[row][0] * rgb[0] + m[row][1] * rgb[1] + m[row][2] * rgb[2] }
    }
}

public struct PhotoEdit: Codable, Hashable, Sendable {
    public var strokes: [InkStroke]?
    public var aspect: PhotoAspect
    public var crop: PhotoCrop
    /// Clockwise quarter turns (0…3).
    public var turns: Int
    /// Straighten, in degrees (clockwise positive), within ±straightenLimit.
    public var straighten: Double
    /// −1…1 each; 0 leaves the photo as it is.
    public var brightness: Double
    public var contrast: Double
    public var saturation: Double
    public var warmth: Double
    public var filter: PhotoFilter?
    /// 0…1: how much of the filter is mixed in.
    public var filterStrength: Double

    public init(aspect: PhotoAspect = .free, crop: PhotoCrop = .full, turns: Int = 0, straighten: Double = 0,
                brightness: Double = 0, contrast: Double = 0, saturation: Double = 0, warmth: Double = 0,
                filter: PhotoFilter? = nil, filterStrength: Double = 1) {
        self.aspect = aspect; self.crop = crop; self.turns = turns; self.straighten = straighten
        self.brightness = brightness; self.contrast = contrast; self.saturation = saturation; self.warmth = warmth
        self.filter = filter; self.filterStrength = filterStrength
    }

    public static let original = PhotoEdit()
    public static let straightenLimit: Double = 45
    /// Live previews are drawn from a copy at most this long (the result uses the original).
    public static let previewEdge: Double = 1200
    public static let swatchEdge: Double = 96
    static let epsilon = 1e-6
    static let lumaWeights: [Double] = [0.2126, 0.7152, 0.0722]

    public subscript(adjustment: PhotoAdjustment) -> Double {
        get {
            switch adjustment {
            case .brightness: return brightness
            case .contrast: return contrast
            case .saturation: return saturation
            case .warmth: return warmth
            }
        }
        set {
            switch adjustment {
            case .brightness: brightness = newValue
            case .contrast: contrast = newValue
            case .saturation: saturation = newValue
            case .warmth: warmth = newValue
            }
        }
    }

    // MARK: Geometry

    /// The photo's size after `turns` clockwise quarter turns.
    public static func frameSize(width: Double, height: Double, turns: Int) -> (width: Double, height: Double) {
        turns % 2 == 1 ? (height, width) : (width, height)
    }

    /// How much a photo turned by `degrees` must grow to still cover its own frame (no empty corners).
    public static func coverScale(width: Double, height: Double, degrees: Double) -> Double {
        let angle = abs(degrees) * .pi / 180
        let cosine = cos(angle), sine = sin(angle)
        return max((width * cosine + height * sine) / width, (width * sine + height * cosine) / height)
    }

    /// The largest centred crop of `aspect` in a frame of this size (Free: the whole frame).
    public static func presetCrop(_ aspect: PhotoAspect, frameWidth: Double, frameHeight: Double) -> PhotoCrop {
        guard let ratio = aspect.ratio else { return .full }
        if frameHeight * ratio <= frameWidth {
            let width = frameHeight * ratio / frameWidth
            return PhotoCrop(x: (1 - width) / 2, y: 0, width: width, height: 1)
        }
        let height = frameWidth / ratio / frameHeight
        return PhotoCrop(x: 0, y: (1 - height) / 2, width: 1, height: height)
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double { min(high, max(low, value)) }

    /// Keep a crop inside the frame and at least `min` of it (shares).
    public static func clampCrop(_ crop: PhotoCrop, min minimum: Double = 0.05) -> PhotoCrop {
        let width = clamp(crop.width, minimum, 1)
        let height = clamp(crop.height, minimum, 1)
        return PhotoCrop(x: clamp(crop.x, 0, 1 - width), y: clamp(crop.y, 0, 1 - height), width: width, height: height)
    }

    /// Move a crop by shares of the frame, stopping at the frame's edges.
    public static func moveCrop(_ crop: PhotoCrop, dx: Double, dy: Double) -> PhotoCrop {
        clampCrop(PhotoCrop(x: crop.x + dx, y: crop.y + dy, width: crop.width, height: crop.height))
    }

    /// Drag one corner of a crop by shares of the frame; the opposite corner stays. With a preset
    /// the crop keeps its aspect (`ratio` is width / height in pixels of the frame).
    public static func resizeCrop(_ crop: PhotoCrop, corner: PhotoCorner, dx: Double, dy: Double,
                                  frameWidth: Double, frameHeight: Double, ratio: Double?, min minimum: Double = 0.08) -> PhotoCrop {
        let west = corner == .nw || corner == .sw
        let north = corner == .nw || corner == .ne
        let anchorX = west ? crop.x + crop.width : crop.x
        let anchorY = north ? crop.y + crop.height : crop.y
        let roomX = west ? anchorX : 1 - anchorX
        let roomY = north ? anchorY : 1 - anchorY
        var width = clamp(crop.width + (west ? -dx : dx), minimum, roomX)
        var height = clamp(crop.height + (north ? -dy : dy), minimum, roomY)
        if let ratio {
            // Shares: height share = width share · frameWidth / (ratio · frameHeight).
            let factor = frameWidth / (ratio * frameHeight)
            // Follow whichever side moved more; then fit inside the room the anchor leaves.
            if abs(dx) * frameWidth >= abs(dy) * frameHeight { height = width * factor } else { width = height / factor }
            let fit = Swift.min(1, roomX / width, roomY / height)
            width *= fit
            height *= fit
            // Too small to keep its aspect here: the crop stays as it was.
            if width < minimum - epsilon || height < minimum - epsilon { return crop }
        }
        return PhotoCrop(x: west ? anchorX - width : anchorX, y: north ? anchorY - height : anchorY, width: width, height: height)
    }

    /// Source pixels → the turned, straightened frame (same size as the turned photo; a
    /// straightened photo is enlarged just enough to cover it).
    public static func frameMatrix(turns: Int, straighten: Double, width: Double, height: Double) -> PhotoMatrix {
        let frame = frameSize(width: width, height: height, turns: turns)
        let grow = coverScale(width: frame.width, height: frame.height, degrees: straighten)
        return PhotoMatrix.translate(frame.width / 2, frame.height / 2)
            .multiplied(by: .rotate(straighten))
            .multiplied(by: .scale(grow, grow))
            .multiplied(by: .rotate(Double(turns * 90)))
            .multiplied(by: .translate(-width / 2, -height / 2))
    }

    /// The output of this edit for a source of this size: the crop at the source's resolution
    /// (at most `maxEdge` long) and the matrix that draws the source into it.
    public func geometry(width: Double, height: Double, maxEdge: Double = .infinity) -> PhotoEditGeometry {
        let frame = Self.frameSize(width: width, height: height, turns: turns)
        let crop = Self.clampCrop(self.crop, min: 0)
        let cropWidth = crop.width * frame.width
        let cropHeight = crop.height * frame.height
        let fit = Swift.min(1, maxEdge / Swift.max(cropWidth, cropHeight))
        let outWidth = Swift.max(1, Int((cropWidth * fit).rounded()))
        let outHeight = Swift.max(1, Int((cropHeight * fit).rounded()))
        let matrix = PhotoMatrix.scale(Double(outWidth) / cropWidth, Double(outHeight) / cropHeight)
            .multiplied(by: .translate(-crop.x * frame.width, -crop.y * frame.height))
            .multiplied(by: Self.frameMatrix(turns: turns, straighten: straighten, width: width, height: height))
        return PhotoEditGeometry(width: outWidth, height: outHeight, matrix: matrix, frameWidth: frame.width, frameHeight: frame.height)
    }

    /// Whether the edit changes the photo's shape (crop, turns or straighten).
    public var changesGeometry: Bool {
        turns % 4 != 0 || abs(straighten) > Self.epsilon || crop.x > Self.epsilon || crop.y > Self.epsilon
            || crop.width < 1 - Self.epsilon || crop.height < 1 - Self.epsilon
    }

    /// Whether the edit changes any pixel colour.
    public var changesColour: Bool {
        [brightness, contrast, saturation, warmth].contains { abs($0) > Self.epsilon } || (filter != nil && filterStrength > Self.epsilon)
    }

    public var isOriginal: Bool { !changesGeometry && !changesColour && (strokes?.isEmpty ?? true) }
    public static func isOriginal(_ edit: PhotoEdit?) -> Bool { edit?.isOriginal ?? true }

    /// After a quarter turn the frame changes shape: keep the preset, centred on the new frame.
    public func turnedClockwise(width: Double, height: Double) -> PhotoEdit {
        var next = self
        next.turns = (turns + 1) % 4
        let frame = Self.frameSize(width: width, height: height, turns: next.turns)
        next.crop = Self.presetCrop(aspect, frameWidth: frame.width, frameHeight: frame.height)
        return next
    }

    public func withAspect(_ aspect: PhotoAspect, width: Double, height: Double) -> PhotoEdit {
        var next = self
        next.aspect = aspect
        let frame = Self.frameSize(width: width, height: height, turns: turns)
        next.crop = Self.presetCrop(aspect, frameWidth: frame.width, frameHeight: frame.height)
        return next
    }

    /// The crop's size in pixels of a source this big (the editor's accessible crop size).
    public func cropPixels(width: Double, height: Double) -> (width: Int, height: Int) {
        let frame = Self.frameSize(width: width, height: height, turns: turns)
        return (Int((crop.width * frame.width).rounded()), Int((crop.height * frame.height).rounded()))
    }

    // MARK: Colour

    /// Brightness, contrast, saturation and warmth as one affine step (nil: none set). The web
    /// applies them in this order with no clamp in between, so composing them is exact.
    public var adjustmentAffine: ColorAffine? {
        var steps: [ColorAffine] = []
        if brightness != 0 { steps.append(.shift(brightness * 100, brightness * 100, brightness * 100)) }
        if contrast != 0 { steps.append(.contrast(1 + contrast * (contrast > 0 ? 1 : 0.8))) }
        if saturation != 0 { steps.append(.saturate(1 + saturation)) }
        if warmth != 0 { steps.append(.shift(warmth * 40, warmth * 8, -warmth * 40)) }
        guard let first = steps.first else { return nil }
        return steps.dropFirst().reduce(first) { $0.then($1) }
    }

    /// Each filter at full strength (web `FILTER_FUNCTIONS`).
    public static func filterAffine(_ filter: PhotoFilter) -> ColorAffine {
        switch filter {
        case .vivid: return ColorAffine.saturate(1.45).then(.contrast(1.12))
        case .warm: return ColorAffine.shift(22, 6, -22).then(.saturate(1.08))
        case .cool: return .shift(-18, 2, 24)
        case .faded:
            return ColorAffine.saturate(0.65).then(ColorAffine(m: [[0.8, 0, 0], [0, 0.8, 0], [0, 0, 0.78]], bias: [36, 36, 40]))
        case .mono:
            let row = lumaWeights.map { $0 * 1.08 }
            let bias = 128 * (1 - 1.08)
            return ColorAffine(m: [row, row, row], bias: [bias, bias, bias])
        case .vintage:
            return ColorAffine(m: [[0.393, 0.769, 0.189], [0.349, 0.686, 0.168], [0.272, 0.534, 0.131]], bias: [0, 0, 0])
        }
    }

    /// The filter's mix share (0: no filter step at all).
    public var filterMix: Double { filter == nil ? 0 : Self.clamp(filterStrength, 0, 1) }

    /// One pixel through the adjustments, then the filter mixed in by strength (0…255 out; web `editPixel`).
    public func editPixel(_ r: Double, _ g: Double, _ b: Double) -> [Int] {
        var rgb = [r, g, b]
        if let adjust = adjustmentAffine { rgb = adjust.apply(rgb) }
        rgb = rgb.map { Self.clamp($0, 0, 255) }
        if let filter, filterStrength > 0 {
            let strength = filterMix
            let filtered = Self.filterAffine(filter).apply(rgb).map { Self.clamp($0, 0, 255) }
            rgb = (0..<3).map { rgb[$0] + (filtered[$0] - rgb[$0]) * strength }
        }
        // JavaScript Math.round: halves go up.
        return rgb.map { Int(($0 + 0.5).rounded(.down)) }
    }

    /// The editor's live preview in the crop tab: the whole turned frame under the crop.
    public var uncropped: PhotoEdit {
        var copy = self
        copy.crop = .full
        return copy
    }
}

/// The composer keeps each attachment's original photo and the settings that made it (web
/// `DraftOriginal`). `kept` is false when only the prepared copy exists (a restored draft):
/// editing starts from that, and there is nothing older to reset to.
public struct PhotoEditOrigin: Equatable, Sendable {
    public var source: Data
    public var edit: PhotoEdit?
    public var kept: Bool
    public var baseDrawing: DrawingVectors?

    public init(source: Data, edit: PhotoEdit? = nil, kept: Bool = true, baseDrawing: DrawingVectors? = nil) {
        self.source = source
        self.edit = edit
        self.kept = kept
        self.baseDrawing = baseDrawing
    }

    /// Done with these settings: nothing to do when they equal the saved ones (web `sameEdit`).
    /// An original-looking edit counts as none.
    public func needsWork(_ edit: PhotoEdit?) -> Bool {
        let next = PhotoEdit.isOriginal(edit) ? nil : edit
        return next != self.edit
    }
}
