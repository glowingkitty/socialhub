import Foundation
import XCTest
@testable import SocialHubKit

final class DrawingTests: XCTestCase {
    func testCorrectsLineCircleRectangleAndArrow() {
        func p(_ x: Double, _ y: Double) -> InkPoint { InkPoint(x: x, y: y) }
        XCTAssertEqual(ShapeCorrection.correct([p(0, 0), p(40, 2), p(100, 1)]), [p(0, 0), p(100, 0)])
        let rectangle = [p(0, 0), p(40, 2), p(80, 0), p(78, 40), p(80, 60), p(40, 59), p(0, 60), p(0, 0)]
        XCTAssertEqual(ShapeCorrection.correct(rectangle), [p(0, 0), p(80, 0), p(80, 60), p(0, 60), p(0, 0)])
        let circle = (0...40).map { i in
            let a = Double(i) * .pi / 20
            return p(100 + 50 * cos(a), 100 + 47 * sin(a))
        }
        let corrected = ShapeCorrection.correct(circle)
        XCTAssertEqual(corrected.count, 73)
        XCTAssertEqual(corrected[0].x - 100, corrected[18].y - 100, accuracy: 0.001)
        XCTAssertEqual(ShapeCorrection.correct([p(0, 0), p(98, 1), p(78, 22), p(100, 0), p(77, -20)]).count, 5)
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
