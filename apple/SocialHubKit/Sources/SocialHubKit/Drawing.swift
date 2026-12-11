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
        guard points.count >= 3, let start = points.first, let end = points.last else { return points }
        let xs = points.map(\.x), ys = points.map(\.y)
        let x = xs.min()!, y = ys.min()!
        let w = xs.max()! - x, h = ys.max()! - y
        let size = hypot(w, h)
        guard size >= 22 else { return points }
        let length = zip(points, points.dropFirst()).reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
        let gap = start.distance(to: end)
        if gap / length > 0.91, points.allSatisfy({ $0.distance(toSegment: start, end) <= max(2, gap * 0.045) }) {
            return [start, InkPoint(x: abs(end.x - start.x) < gap * 0.09 ? start.x : end.x,
                                    y: abs(end.y - start.y) < gap * 0.09 ? start.y : end.y)]
        }
        if gap < size * 0.24, min(w, h) > 16, length > size * 2.2, length < size * 3.6 {
            let cx = x + w / 2, cy = y + h / 2
            let corners = [InkPoint(x: x, y: y), InkPoint(x: x + w, y: y), InkPoint(x: x + w, y: y + h), InkPoint(x: x, y: y + h)]
            let boxError = points.reduce(0.0) { total, p in total + min(p.x - x, x + w - p.x, p.y - y, y + h - p.y) } / Double(points.count)
            if boxError / min(w, h) < 0.055, corners.allSatisfy({ c in points.contains { $0.distance(to: c) < size * 0.18 } }) {
                return corners + [corners[0]]
            }
            let ellipseError = points.reduce(0.0) { total, p in
                total + abs(hypot((p.x - cx) * 2 / w, (p.y - cy) * 2 / h) - 1)
            } / Double(points.count)
            if ellipseError < 0.14 {
                let nearCircle = min(w, h) / max(w, h) > 0.82
                let rx = nearCircle ? (w + h) / 4 : w / 2
                let ry = nearCircle ? (w + h) / 4 : h / 2
                return (0...72).map { i in
                    let angle = Double(i) * .pi / 36
                    return InkPoint(x: cx + cos(angle) * rx, y: cy + sin(angle) * ry)
                }
            }
        }
        return arrow(points, size: size) ?? points
    }

    private static func simplified(_ points: ArraySlice<InkPoint>, tolerance: Double) -> [InkPoint] {
        guard let start = points.first, let end = points.last else { return [] }
        var furthest = tolerance
        var split: Int?
        for i in points.indices.dropFirst().dropLast() {
            let distance = points[i].distance(toSegment: start, end)
            if distance > furthest { furthest = distance; split = i }
        }
        guard let split else { return [start, end] }
        return simplified(points[...split], tolerance: tolerance).dropLast() + simplified(points[split...], tolerance: tolerance)
    }

    private static func arrow(_ points: [InkPoint], size: Double) -> [InkPoint]? {
        let path = simplified(points[...], tolerance: size * 0.045)
        guard path.count == 5, path[1].distance(to: path[3]) < size * 0.13 else { return nil }
        let start = path[0]
        let tip = InkPoint(x: (path[1].x + path[3].x) / 2, y: (path[1].y + path[3].y) / 2)
        let shaft = start.distance(to: tip)
        guard shaft >= size * 0.72 else { return nil }
        let dx = (tip.x - start.x) / shaft, dy = (tip.y - start.y) / shaft
        let wings = [path[2], path[4]].map { p in
            (back: (tip.x - p.x) * dx + (tip.y - p.y) * dy, side: (p.x - tip.x) * -dy + (p.y - tip.y) * dx)
        }
        guard wings.allSatisfy({ $0.back > shaft * 0.08 && $0.back < shaft * 0.45 && abs($0.side) > shaft * 0.07 }),
              wings[0].side * wings[1].side < 0 else { return nil }
        let back = (wings[0].back + wings[1].back) / 2
        let side = (abs(wings[0].side) + abs(wings[1].side)) / 2
        func wing(_ sign: Double) -> InkPoint {
            InkPoint(x: tip.x - back * dx - sign * side * dy, y: tip.y - back * dy + sign * side * dx)
        }
        return [start, tip, wing(1), tip, wing(-1)]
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
