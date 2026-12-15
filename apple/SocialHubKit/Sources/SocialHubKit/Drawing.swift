import Foundation

public struct InkPoint: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }

    public func distance(to other: Self) -> Double { hypot(x - other.x, y - other.y) }
    private func mix(_ other: Self, _ t: Double) -> Self {
        Self(x: x + (other.x - x) * t, y: y + (other.y - y) * t)
    }
    public func distance(toSegment a: Self, _ b: Self) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        let t = length == 0 ? 0 : min(1, max(0, ((x - a.x) * dx + (y - a.y) * dy) / length))
        return distance(to: a.mix(b, t))
    }
}

public struct InkStroke: Codable, Hashable, Sendable {
    public var color: String
    public var width: Double
    public var points: [InkPoint]
    public init(color: String, width: Double, points: [InkPoint]) {
        self.color = color; self.width = width; self.points = points
    }

    public func correctingShape(in display: CGSize) -> Self {
        guard display.width > 0, display.height > 0 else { return self }
        let fitted = ShapeCorrection.correct(points.map {
            InkPoint(x: $0.x * display.width, y: $0.y * display.height)
        })
        return Self(color: color, width: width,
                    points: fitted.map { InkPoint(x: $0.x / display.width, y: $0.y / display.height) })
    }
}

public enum SketchPenWidth: Int, CaseIterable, Sendable {
    case thin, medium, thick

    public var width: Double {
        switch self {
        case .thin: 0.005
        case .medium: 0.012
        case .thick: 0.024
        }
    }

    public var previewDiameter: CGFloat {
        switch self {
        case .thin: 6
        case .medium: 12
        case .thick: 20
        }
    }
}

/// A view transform only. Ink stays in normalized canvas coordinates.
public struct DrawingViewport: Equatable, Sendable {
    public private(set) var scale: CGFloat = 1
    public private(set) var offset = CGPoint.zero
    public init() {}

    public func canvasBounds(in size: CGSize, canvas: CGSize) -> CGRect {
        let width = canvas.width * scale, height = canvas.height * scale
        func origin(_ available: CGFloat, _ length: CGFloat, _ translation: CGFloat) -> CGFloat {
            let limit = max(0, (length - available) / 2)
            return (available - length) / 2 + max(-limit, min(limit, translation))
        }
        return CGRect(x: origin(size.width, width, offset.x * canvas.width),
                      y: origin(size.height, height, offset.y * canvas.height), width: width, height: height)
    }

    public func canvasPoint(at location: CGPoint, in size: CGSize, canvas: CGSize? = nil, clamp: Bool = true) -> InkPoint? {
        let bounds = canvasBounds(in: size, canvas: canvas ?? size)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let x = (location.x - bounds.minX) / bounds.width, y = (location.y - bounds.minY) / bounds.height
        guard clamp || ((0...1).contains(x) && (0...1).contains(y)) else { return nil }
        return InkPoint(x: min(1, max(0, x)), y: min(1, max(0, y)))
    }

    public func transformed(by ratio: CGFloat, from anchor: CGPoint, to center: CGPoint, in size: CGSize, canvas: CGSize? = nil) -> Self {
        let canvas = canvas ?? size
        guard canvas.width > 0, canvas.height > 0 else { return self }
        let bounds = canvasBounds(in: size, canvas: canvas)
        var result = self
        let next = max(1, min(5, scale * ratio))
        func position(_ start: CGFloat, _ end: CGFloat, _ oldCenter: CGFloat, _ available: CGFloat, _ length: CGFloat) -> CGFloat {
            let limit = max(0, (next - available / length) / 2)
            let translation = (end - available / 2) / length - (start - oldCenter) / length * next / scale
            return max(-limit, min(limit, translation))
        }
        result.scale = next
        result.offset = CGPoint(x: position(anchor.x, center.x, bounds.midX, size.width, canvas.width),
                                y: position(anchor.y, center.y, bounds.midY, size.height, canvas.height))
        return result
    }
}

public struct DrawingVectors: Codable, Hashable, Sendable {
    public var version = 1
    public var strokes: [InkStroke]
    public init(strokes: [InkStroke]) { self.strokes = strokes }
    public var encoded: String? {
        guard !strokes.isEmpty, let data = try? JSONEncoder().encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// Single-stroke shape correction. Input points are in display units.
public enum ShapeCorrection {
    public static func correct(_ points: [InkPoint]) -> [InkPoint] {
        guard points.count >= 2 else { return points }
        let xs = points.map(\.x), ys = points.map(\.y)
        let size = hypot(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        guard size >= 20 else { return points }
        let samples = resample(points, count: 65)
        let length = zip(samples, samples.dropFirst()).reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
        let gap = samples[0].distance(to: samples[64])
        if let straight = line(samples, gap: gap, length: length) { return straight }

        // Find the closest join near the seam, trimming a short overshoot when present.
        var first = 0, last = 64, join = gap
        for i in 0...5 {
            for j in 59...64 {
                let candidate = samples[i].distance(to: samples[j])
                if candidate + size * 0.025 < join {
                    first = i; last = j; join = candidate
                }
            }
        }
        if gap <= size * 0.37, join <= size * 0.17, length > size * 1.65, length < size * 4.25 {
            let path = Array(samples[first...last])
            let ring = Array(resample(path + [path[0]], count: 65).dropLast())
            let winding = ring.indices.reduce(0.0) { sum, index in
                sum + turn(ring[(index + 63) % 64], ring[index], ring[(index + 1) % 64])
            }
            if abs(abs(winding) - 2 * .pi) < 0.1 { return polygon(ring, size: size) ?? ellipse(ring) ?? points }
        }
        return arrow(samples, size: size) ?? points
    }

    private static func mix(_ a: InkPoint, _ b: InkPoint, _ fraction: Double) -> InkPoint {
        InkPoint(x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction)
    }
    private static func minus(_ a: InkPoint, _ b: InkPoint) -> InkPoint {
        InkPoint(x: a.x - b.x, y: a.y - b.y)
    }
    private static func dot(_ a: InkPoint, _ b: InkPoint) -> Double { a.x * b.x + a.y * b.y }
    private static func cross(_ a: InkPoint, _ b: InkPoint) -> Double { a.x * b.y - a.y * b.x }
    private static func turn(_ a: InkPoint, _ b: InkPoint, _ c: InkPoint) -> Double {
        let u = minus(b, a), v = minus(c, b)
        return atan2(cross(u, v), dot(u, v))
    }

    private static func resample(_ points: [InkPoint], count: Int) -> [InkPoint] {
        var lengths = [0.0]
        for index in 1..<points.count {
            lengths.append(lengths[index - 1] + points[index - 1].distance(to: points[index]))
        }
        let total = lengths[points.count - 1]
        var segment = 1
        return (0..<count).map { index in
            let target = total * Double(index) / Double(count - 1)
            while segment < lengths.count - 1 && lengths[segment] < target { segment += 1 }
            let span = lengths[segment] - lengths[segment - 1]
            return mix(points[segment - 1], points[segment], span > 0 ? (target - lengths[segment - 1]) / span : 0)
        }
    }

    private static func simplify(_ points: ArraySlice<InkPoint>, tolerance: Double) -> [InkPoint] {
        let start = points.first!, end = points.last!
        var far = tolerance, split: Int?
        for index in points.indices.dropFirst().dropLast() {
            let distance = points[index].distance(toSegment: start, end)
            if distance > far { far = distance; split = index }
        }
        guard let split else { return [start, end] }
        return simplify(points[...split], tolerance: tolerance).dropLast() + simplify(points[split...], tolerance: tolerance)
    }

    private static let compass: [InkPoint] = {
        let diagonal = sqrt(0.5)
        return [InkPoint(x: 1, y: 0), InkPoint(x: diagonal, y: diagonal),
                InkPoint(x: 0, y: 1), InkPoint(x: -diagonal, y: diagonal),
                InkPoint(x: -1, y: 0), InkPoint(x: -diagonal, y: -diagonal),
                InkPoint(x: 0, y: -1), InkPoint(x: diagonal, y: -diagonal)]
    }()

    private static func snappedDirection(_ angle: Double, diagonals: Bool = false) -> InkPoint? {
        let step = Double.pi / (diagonals ? 4 : 2)
        let nearest = (angle / step).rounded()
        guard abs(angle - nearest * step) <= .pi / 18 else { return nil }
        return compass[(Int(nearest) * (diagonals ? 1 : 2) + 8) % 8]
    }

    private static func line(_ samples: [InkPoint], gap: Double, length: Double) -> [InkPoint]? {
        guard gap / length >= 0.76 else { return nil }
        let start = samples[0], end = samples[samples.count - 1]
        let errors = samples.map { $0.distance(toSegment: start, end) }
        guard errors.max()! <= max(3, gap * 0.067),
              errors.reduce(0, +) / Double(errors.count) <= max(1.6, gap * 0.036) else { return nil }
        guard let direction = snappedDirection(atan2(end.y - start.y, end.x - start.x), diagonals: true) else { return [start, end] }
        let middle = mix(start, end, 0.5)
        let dx = direction.x * gap / 2, dy = direction.y * gap / 2
        return [InkPoint(x: middle.x - dx, y: middle.y - dy), InkPoint(x: middle.x + dx, y: middle.y + dy)]
    }

    private static func polygon(_ ring: [InkPoint], size: Double) -> [InkPoint]? {
        let n = ring.count
        let bends = ring.indices.map { abs(turn(ring[($0 + n - 4) % n], ring[$0], ring[($0 + 4) % n])) }
        let start = bends.firstIndex(of: bends.max()!)!
        let cyclic = Array(ring[start...]) + ring[...start]
        var corners = Array(simplify(cyclic[...], tolerance: max(2, size * 0.073)).dropLast())

        // Round corners can look like two nearby vertices. Intersect the surrounding edges.
        for _ in 0..<2 where corners.count > 3 {
            let count = corners.count
            func at(_ index: Int) -> InkPoint { corners[(index + count) % count] }
            if let weak = corners.indices.first(where: { abs(turn(at($0 - 1), corners[$0], at($0 + 1))) < 0.48 }) {
                corners.remove(at: weak)
                continue
            }
            guard let short = corners.indices.first(where: { corners[$0].distance(to: at($0 + 1)) < size * 0.18 }) else { break }
            let a = at(short), b = at(short + 1)
            let u = minus(a, at(short - 1)), v = minus(at(short + 2), b)
            let determinant = cross(u, v)
            guard abs(determinant) >= 1e-6 else { break }
            let along = cross(minus(b, a), v) / determinant
            let corner = InkPoint(x: a.x + along * u.x, y: a.y + along * u.y)
            guard corner.distance(to: a) <= size * 0.18, corner.distance(to: b) <= size * 0.18 else { break }
            corners[short] = corner
            corners.remove(at: (short + 1) % count)
        }
        let count = corners.count
        guard count == 3 || count == 4 else { return nil }
        let angles = corners.indices.map { turn(corners[($0 + count - 1) % count], corners[$0], corners[($0 + 1) % count]) }
        guard corners.indices.allSatisfy({ corners[$0].distance(to: corners[($0 + 1) % count]) >= size * 0.18 }),
              angles.allSatisfy({ $0.sign == angles[0].sign && abs($0) > 0.52 && abs($0) < 2.85 }) else { return nil }
        if count == 3 {
            var fitted = corners
            for i in corners.indices {
                let j = (i + 1) % count
                let a = corners[i], b = corners[j]
                let direction = snappedDirection(atan2(b.y - a.y, b.x - a.x))
                if direction?.x == 0 {
                    let x = (a.x + b.x) / 2
                    fitted[i].x = x; fitted[j].x = x
                }
                if direction?.y == 0 {
                    let y = (a.y + b.y) / 2
                    fitted[i].y = y; fitted[j].y = y
                }
            }
            return fitted + [fitted[0]]
        }
        guard angles.allSatisfy({ abs(abs($0) - .pi / 2) <= 0.43 }) else { return nil }

        let a = corners[0], b = corners[1], c = corners[2], d = corners[3]
        let u = mix(minus(b, a), minus(c, d), 0.5), v = mix(minus(d, a), minus(c, b), 0.5)
        let handedness = angles[0] > 0 ? 1.0 : -1.0
        let theta = atan2(u.y - handedness * v.x, u.x + handedness * v.y)
        let x = snappedDirection(theta) ?? InkPoint(x: cos(theta), y: sin(theta))
        let y = InkPoint(x: -handedness * x.y, y: handedness * x.x)
        var halfWidth = dot(u, x) / 2, halfHeight = dot(v, y) / 2
        if min(halfWidth, halfHeight) / max(halfWidth, halfHeight) > 0.88 {
            halfWidth = (halfWidth + halfHeight) / 2
            halfHeight = halfWidth
        }
        let center = mix(mix(a, c, 0.5), mix(b, d, 0.5), 0.5)
        let signs: [(Double, Double)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        let fitted = signs.map { i, j in
            InkPoint(x: center.x + i * halfWidth * x.x + j * halfHeight * y.x,
                     y: center.y + i * halfWidth * x.y + j * halfHeight * y.y)
        }
        return fitted + [fitted[0]]
    }

    private struct Ellipse {
        let error: Double
        let x: InkPoint
        let y: InkPoint
        let cx: Double
        let cy: Double
        var rx: Double
        var ry: Double
    }

    private static func ellipse(_ ring: [InkPoint]) -> [InkPoint]? {
        var best: Ellipse?
        for index in 0..<36 {
            let theta = Double(index) * .pi / 72
            let x = InkPoint(x: cos(theta), y: sin(theta)), y = InkPoint(x: -x.y, y: x.x)
            let xs = ring.map { dot($0, x) }, ys = ring.map { dot($0, y) }
            let left = xs.min()!, right = xs.max()!, top = ys.min()!, bottom = ys.max()!
            let cx = (left + right) / 2, cy = (top + bottom) / 2
            let rx = (right - left) / 2, ry = (bottom - top) / 2
            guard min(rx, ry) >= 6, min(rx, ry) / max(rx, ry) >= 0.22 else { continue }
            let radii = zip(xs, ys).map { hypot(($0.0 - cx) / rx, ($0.1 - cy) / ry) }
            let error = radii.reduce(0.0) { $0 + abs($1 - 1) } / Double(ring.count)
            if error <= 0.115, radii.min()! > 0.68, error < (best?.error ?? .infinity) {
                best = Ellipse(error: error, x: x, y: y, cx: cx, cy: cy, rx: rx, ry: ry)
            }
        }
        guard var fit = best else { return nil }
        if min(fit.rx, fit.ry) / max(fit.rx, fit.ry) > 0.84 {
            fit.rx = (fit.rx + fit.ry) / 2
            fit.ry = fit.rx
        }
        let fitted = (0..<72).map { index in
            let angle = Double(index) * .pi / 36
            let u = fit.cx + fit.rx * cos(angle), v = fit.cy + fit.ry * sin(angle)
            return InkPoint(x: u * fit.x.x + v * fit.y.x, y: u * fit.x.y + v * fit.y.y)
        }
        return fitted + [fitted[0]]
    }

    private static func arrow(_ samples: [InkPoint], size: Double) -> [InkPoint]? {
        let path = simplify(samples[...], tolerance: max(2, size * 0.04))
        guard path.count == 5, path[1].distance(to: path[3]) <= size * 0.16 else { return nil }
        let start = path[0], tip = mix(path[1], path[3], 0.5)
        let shaft = start.distance(to: tip)
        guard shaft >= size * 0.72 else { return nil }
        let dx = (tip.x - start.x) / shaft, dy = (tip.y - start.y) / shaft
        let wings = [path[2], path[4]].map { p in
            (back: (tip.x - p.x) * dx + (tip.y - p.y) * dy,
             side: (p.x - tip.x) * -dy + (p.y - tip.y) * dx)
        }
        guard wings.allSatisfy({ $0.back > shaft * 0.06 && $0.back < shaft * 0.48 &&
                                abs($0.side) > shaft * 0.06 && abs($0.side) < shaft * 0.42 }),
              wings[0].side * wings[1].side < 0 else { return nil }
        let back = (wings[0].back + wings[1].back) / 2
        let side = (abs(wings[0].side) + abs(wings[1].side)) / 2
        let axis = snappedDirection(atan2(dy, dx))
        let direction = axis ?? InkPoint(x: dx, y: dy)
        let middle = mix(start, tip, 0.5)
        let tail = axis.map { InkPoint(x: middle.x - $0.x * shaft / 2, y: middle.y - $0.y * shaft / 2) } ?? start
        let head = axis.map { InkPoint(x: middle.x + $0.x * shaft / 2, y: middle.y + $0.y * shaft / 2) } ?? tip
        func wing(_ sign: Double) -> InkPoint {
            InkPoint(x: head.x - back * direction.x - sign * side * direction.y,
                     y: head.y - back * direction.y + sign * side * direction.x)
        }
        return [tail, head, wing(1), head, wing(-1)]
    }
}

public extension InkStroke {
    /// Translate between the oriented image and a profile crop.
    func projected(width: Double, height: Double, crop: CropRect, inverse: Bool = false) -> Self {
        let scale = min(width, height) / min(crop.width, crop.height)
        return Self(color: color, width: self.width * (inverse ? 1 / scale : scale), points: points.map { point in
            if inverse {
                return InkPoint(x: (crop.x + point.x * crop.width) / width, y: (crop.y + point.y * crop.height) / height)
            }
            return InkPoint(x: (point.x * width - crop.x) / crop.width, y: (point.y * height - crop.y) / crop.height)
        })
    }
}
