import Foundation
import XCTest
@testable import SocialHubKit

final class DrawingTests: XCTestCase {
    func testStrokeTraceAccuracy() throws {
        struct Trace: Decodable {
            let name: String
            let shape: String
            let points: [InkPoint]
        }
        let root = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let fixture = root.appendingPathComponent("tests/fixtures/drawing-strokes.json")
        let traces = try JSONDecoder().decode([Trace].self, from: Data(contentsOf: fixture))
        var misses: [String] = []
        for trace in traces {
            let fitted = ShapeCorrection.correct(trace.points)
            let shape = fittedShape(fitted, input: trace.points)
            if trace.shape == "freehand" {
                XCTAssertEqual(shape, trace.shape, trace.name)
            } else if shape != trace.shape {
                misses.append("\(trace.name): expected \(trace.shape), got \(shape)")
            }
        }
        let shapes = traces.filter { $0.shape != "freehand" }.count
        print("Shape correction: \(shapes - misses.count)/\(shapes) fitted")
        XCTAssertLessThanOrEqual(misses.count, Int(Double(shapes) * 0.05), misses.joined(separator: "\n"))
    }

    private func fittedShape(_ fit: [InkPoint], input: [InkPoint]) -> String {
        if fit == input { return "freehand" }
        switch fit.count {
        case 2: return "line"
        case 4: return "triangle"
        case 5:
            if fit[1] == fit[3] { return "arrow" }
            let dx = fit[1].x - fit[0].x, dy = fit[1].y - fit[0].y
            let ex = fit[2].x - fit[1].x, ey = fit[2].y - fit[1].y
            XCTAssertEqual(dx * ex + dy * ey, 0, accuracy: 0.00001)
            return abs(hypot(dx, dy) - hypot(ex, ey)) < 0.001 ? "square" : "rectangle"
        case 73:
            let center = InkPoint(x: (fit[0].x + fit[36].x) / 2, y: (fit[0].y + fit[36].y) / 2)
            return abs(fit[0].distance(to: center) - fit[18].distance(to: center)) < 0.001 ? "circle" : "ellipse"
        default: return "unknown"
        }
    }

    func testRoundTripsNormalizedVectorsAndKeepsExistingEditsDecodable() throws {
        let vectors = DrawingVectors(strokes: [InkStroke(color: "#151515", width: 0.012, points: [InkPoint(x: 0.2, y: 0.3)])])
        let data = try XCTUnwrap(vectors.encoded?.data(using: .utf8))
        XCTAssertEqual(try JSONDecoder().decode(DrawingVectors.self, from: data), vectors)
        var edit = PhotoEdit.original
        edit.strokes = vectors.strokes
        XCTAssertFalse(edit.isOriginal)
        XCTAssertNil(try JSONDecoder().decode(PhotoEdit.self, from: JSONEncoder().encode(PhotoEdit.original)).strokes)
    }
}

extension DrawingTests {
    func testSketchZoomAndPanPreserveCanvasPosition() throws {
        let fit = DrawingViewport()
        let size = CGSize(width: 400, height: 300)
        let anchor = CGPoint(x: 200, y: 150)
        let center = CGPoint(x: 232, y: 174)
        let zoomed = fit.transformed(by: 2, from: anchor, to: center, in: size)
        XCTAssertEqual(zoomed.scale, 2)
        let point = try XCTUnwrap(zoomed.canvasPoint(at: center, in: size))
        XCTAssertEqual(point.x, 0.5, accuracy: 0.00001)
        XCTAssertEqual(point.y, 0.5, accuracy: 0.00001)
        XCTAssertEqual(fit.canvasPoint(at: anchor, in: size), InkPoint(x: 0.5, y: 0.5))

        let resized = try XCTUnwrap(zoomed.canvasPoint(at: CGPoint(x: 116, y: 87), in: CGSize(width: 200, height: 150)))
        XCTAssertEqual(resized.x, point.x, accuracy: 0.00001)
        XCTAssertEqual(resized.y, point.y, accuracy: 0.00001)
        XCTAssertEqual(zoomed.transformed(by: 0.1, from: center, to: anchor, in: size), fit)
        XCTAssertEqual(zoomed.transformed(by: 9, from: center, to: anchor, in: size).scale, 5)
    }

    func testSnappingPreservesEachSketchPenWidth() throws {
        for preset in SketchPenWidth.allCases {
            let input = InkStroke(color: "#2675e6", width: preset.width, points: [
                InkPoint(x: 0.15, y: 0.3), InkPoint(x: 0.45, y: 0.304), InkPoint(x: 0.75, y: 0.3),
            ])
            let snapped = input.correctingShape(in: CGSize(width: 800, height: 600))
            XCTAssertEqual(snapped.points.count, 2)
            XCTAssertEqual(snapped.width, preset.width)
            XCTAssertEqual(snapped.color, input.color)
            XCTAssertEqual(try JSONDecoder().decode(InkStroke.self, from: JSONEncoder().encode(snapped)), snapped)
        }
    }

    func testNearClosedCircleAfterRectangle() {
        let rectangle = [InkPoint(x: 0, y: 0), InkPoint(x: 85, y: 0), InkPoint(x: 85, y: 55),
                         InkPoint(x: 0, y: 55), InkPoint(x: 0, y: 0)]
        let circle = (0...30).map { index in
            let angle = Double(index) * (2 * .pi - 0.32) / 30
            return InkPoint(x: 120 + 30 * cos(angle), y: 55 + 29 * sin(angle))
        }
        let corrected = [rectangle, circle].map(ShapeCorrection.correct)
        XCTAssertEqual(corrected.map(\.count), [5, 73])
        XCTAssertEqual(corrected[1].first, corrected[1].last)
    }
}

extension DrawingTests {
    private func rotated(_ points: [InkPoint], by degrees: Double) -> [InkPoint] {
        let angle = degrees * .pi / 180
        return points.map { InkPoint(x: $0.x * cos(angle) - $0.y * sin(angle), y: $0.x * sin(angle) + $0.y * cos(angle)) }
    }

    func testLinesSnapToCompassAnglesOnlyWithinTolerance() {
        let line = [InkPoint(x: 0, y: 0), InkPoint(x: 100, y: 0)]
        let cases: [(Double, Double)] = [(-8, 0), (38, 45), (-52, -45), (97, 90), (173, 180), (13, 13), (32, 32), (76, 76)]
        for (angle, expected) in cases {
            let fitted = ShapeCorrection.correct(rotated(line, by: angle))
            let dx = fitted[1].x - fitted[0].x, dy = fitted[1].y - fitted[0].y
            XCTAssertEqual(abs(atan2(dy, dx) * 180 / .pi), abs(expected), accuracy: 1e-8, "input angle \(angle)")
            XCTAssertEqual(hypot(dx, dy), 100, accuracy: 1e-8)
        }
    }

    func testNearAxisRectanglesAreExactlyAlignedAndLargerRotationsRemain() {
        let rectangle = [InkPoint(x: 0, y: 0), InkPoint(x: 120, y: 0), InkPoint(x: 120, y: 75),
                         InkPoint(x: 0, y: 75), InkPoint(x: 0, y: 0)]
        for angle in [-8.0, 8, 98, 18] {
            let fitted = ShapeCorrection.correct(rotated(rectangle, by: angle))
            XCTAssertEqual(fitted.count, 5)
            XCTAssertEqual(fitted.first, fitted.last)
            for (p, next) in zip(fitted, fitted.dropFirst()) {
                if angle == 18 { XCTAssertGreaterThan(min(abs(next.x - p.x), abs(next.y - p.y)), 10) }
                else { XCTAssertTrue(p.x == next.x || p.y == next.y, "input angle \(angle)") }
            }
        }
    }

    func testTriangleSnapsRecognizedNearAxisEdges() {
        let triangle = [InkPoint(x: 0, y: 0), InkPoint(x: 110, y: 0), InkPoint(x: 0, y: 95), InkPoint(x: 0, y: 0)]
        let fitted = ShapeCorrection.correct(rotated(triangle, by: -7))
        XCTAssertEqual(fitted.count, 4)
        let edges = Array(zip(fitted, fitted.dropFirst()))
        XCTAssertTrue(edges.contains { $0.0.x == $0.1.x })
        XCTAssertTrue(edges.contains { $0.0.y == $0.1.y })
    }

    func testSketchViewportRevealsEnlargedPaperBeyondItsFitBounds() throws {
        let stage = CGSize(width: 360, height: 600)
        let paper = CGSize(width: 360, height: 270)
        let center = CGPoint(x: 180, y: 300)
        let fit = DrawingViewport()
        XCTAssertEqual(fit.canvasBounds(in: stage, canvas: paper), CGRect(x: 0, y: 165, width: 360, height: 270))
        XCTAssertNil(fit.canvasPoint(at: CGPoint(x: 180, y: 30), in: stage, canvas: paper, clamp: false))
        let moved = CGPoint(x: 210, y: 340)
        let zoomed = fit.transformed(by: 3, from: center, to: moved, in: stage, canvas: paper)
        let bounds = zoomed.canvasBounds(in: stage, canvas: paper)
        XCTAssertLessThan(bounds.minY, 0)
        XCTAssertGreaterThan(bounds.maxY, stage.height)
        XCTAssertEqual(bounds.width / bounds.height, 4.0 / 3.0, accuracy: 1e-8)
        let point = try XCTUnwrap(zoomed.canvasPoint(at: moved, in: stage, canvas: paper, clamp: false))
        XCTAssertEqual(point.x, 0.5, accuracy: 1e-8)
        XCTAssertEqual(point.y, 0.5, accuracy: 1e-8)
        XCTAssertEqual(zoomed.transformed(by: 1.0 / 3, from: moved, to: center, in: stage, canvas: paper), fit)
    }
}
