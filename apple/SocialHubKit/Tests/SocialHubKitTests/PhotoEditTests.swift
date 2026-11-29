// Photo edit math (web frontend/tests/unit/photo-edit.spec.ts, the same cases).
import XCTest
@testable import SocialHubKit

final class PhotoEditTests: XCTestCase {
    private let original = PhotoEdit.original

    func testPresetsGiveTheLargestCentredCropOfTheirAspectAndFreeKeepsTheWholeFrame() {
        XCTAssertEqual(PhotoEdit.presetCrop(.free, frameWidth: 1600, frameHeight: 900), .full)
        for (aspect, ratio) in [(PhotoAspect.square, 1.0), (.fourFive, 0.8), (.sixteenNine, 16.0 / 9.0)] {
            for (width, height) in [(1600.0, 900.0), (900.0, 1600.0), (1000.0, 1000.0)] {
                let crop = PhotoEdit.presetCrop(aspect, frameWidth: width, frameHeight: height)
                XCTAssertEqual(crop.width * width / (crop.height * height), ratio, accuracy: 1e-6)
                XCTAssertEqual(max(crop.width, crop.height), 1, accuracy: 1e-6)
                XCTAssertEqual(crop.x + crop.width / 2, 0.5, accuracy: 1e-6)
                XCTAssertEqual(crop.y + crop.height / 2, 0.5, accuracy: 1e-6)
            }
        }
        XCTAssertEqual(PhotoAspect.allCases.map(\.label), ["Free", "Square", "4:5", "16:9"])
        XCTAssertEqual(PhotoFilter.allCases.map(\.label), ["Vivid", "Warm", "Cool", "Faded", "Mono", "Vintage"])
        XCTAssertEqual(PhotoAdjustment.allCases.map(\.label), ["Brightness", "Contrast", "Saturation", "Warmth"])
    }

    func testTheOutputOfACropHasThePresetAspectAtTheSourceResolutionCappedAtTheFullSize() {
        for (aspect, ratio) in [(PhotoAspect.square, 1.0), (.fourFive, 0.8), (.sixteenNine, 16.0 / 9.0)] {
            let out = original.withAspect(aspect, width: 4000, height: 3000).geometry(width: 4000, height: 3000, maxEdge: 2560)
            XCTAssertLessThan(abs(Double(out.width) / Double(out.height) - ratio), 0.002)
            XCTAssertEqual(max(out.width, out.height), 2560)
        }
        let small = original.withAspect(.square, width: 800, height: 600).geometry(width: 800, height: 600, maxEdge: 2560)
        XCTAssertEqual([small.width, small.height], [600, 600])
        let whole = original.geometry(width: 800, height: 600, maxEdge: 2560)
        XCTAssertEqual([whole.width, whole.height], [800, 600])
    }

    func testAQuarterTurnSwapsTheFrameAndMapsTheCornersClockwise() {
        let turned = original.turnedClockwise(width: 400, height: 300)
        XCTAssertEqual(turned.turns, 1)
        let out = turned.geometry(width: 400, height: 300)
        XCTAssertEqual([out.width, out.height], [300, 400])
        // Clockwise: the source's top-left lands top-right, its bottom-left lands top-left.
        let topLeft = out.matrix.apply(0, 0)
        XCTAssertEqual(topLeft.x, 300, accuracy: 1e-6)
        XCTAssertEqual(topLeft.y, 0, accuracy: 1e-6)
        let bottomLeft = out.matrix.apply(0, 300)
        XCTAssertEqual(bottomLeft.x, 0, accuracy: 1e-6)
        XCTAssertEqual(bottomLeft.y, 0, accuracy: 1e-6)
        // Four turns are the original again; a preset is kept across turns.
        var edit = original.withAspect(.sixteenNine, width: 400, height: 300)
        for _ in 0..<4 { edit = edit.turnedClockwise(width: 400, height: 300) }
        XCTAssertEqual(edit.turns, 0)
        XCTAssertEqual(edit.aspect, .sixteenNine)
        let once = original.withAspect(.sixteenNine, width: 400, height: 300).turnedClockwise(width: 400, height: 300)
        let geometry = once.geometry(width: 400, height: 300)
        XCTAssertLessThan(abs(Double(geometry.width) / Double(geometry.height) - 16.0 / 9.0), 0.01)
    }

    func testStraighteningEnlargesThePhotoJustEnoughToCoverItsFrame() {
        XCTAssertEqual(PhotoEdit.coverScale(width: 400, height: 300, degrees: 0), 1)
        for degrees in [-45.0, -12.5, 7, 30, 45] {
            let m = PhotoEdit.frameMatrix(turns: 0, straighten: degrees, width: 400, height: 300)
            let det = m.determinant
            // Every frame corner maps back inside the source photo.
            for (x, y) in [(0.0, 0.0), (400, 0), (0, 300), (400, 300)] {
                let sx = (m.d * (x - m.e) - m.c * (y - m.f)) / det
                let sy = (-m.b * (x - m.e) + m.a * (y - m.f)) / det
                XCTAssertGreaterThanOrEqual(sx, -1e-6); XCTAssertLessThanOrEqual(sx, 400 + 1e-6)
                XCTAssertGreaterThanOrEqual(sy, -1e-6); XCTAssertLessThanOrEqual(sy, 300 + 1e-6)
            }
            // The centre stays in the centre.
            let centre = m.apply(200, 150)
            XCTAssertEqual(centre.x, 200, accuracy: 1e-6)
            XCTAssertEqual(centre.y, 150, accuracy: 1e-6)
        }
    }

    func testTheCoreImageMatrixIsTheSameMappingInYUpSpace() {
        // A 400×300 source turned once into a 300×400 output.
        let out = original.turnedClockwise(width: 400, height: 300).geometry(width: 400, height: 300)
        let ci = out.ciMatrix(sourceHeight: 300)
        // The source's top-left (y-up: 0, 300) lands at the output's top-right (y-up: 300, 400).
        let topLeft = ci.apply(0, 300)
        XCTAssertEqual(topLeft.x, 300, accuracy: 1e-6)
        XCTAssertEqual(topLeft.y, 400, accuracy: 1e-6)
        // Its bottom-left (y-up: 0, 0) lands at the output's top-left (y-up: 0, 400).
        let bottomLeft = ci.apply(0, 0)
        XCTAssertEqual(bottomLeft.x, 0, accuracy: 1e-6)
        XCTAssertEqual(bottomLeft.y, 400, accuracy: 1e-6)
    }

    func testCropsMoveAndResizeInsideTheFrameAndKeepAPresetAspect() {
        let crop = PhotoEdit.presetCrop(.square, frameWidth: 1600, frameHeight: 900)
        XCTAssertEqual(PhotoEdit.moveCrop(crop, dx: 1, dy: 0).x, 1 - crop.width, accuracy: 1e-6)
        XCTAssertEqual(PhotoEdit.moveCrop(crop, dx: -1, dy: 0).x, 0)
        XCTAssertEqual(PhotoEdit.clampCrop(PhotoCrop(x: -1, y: 0.9, width: 2, height: 0.5)), PhotoCrop(x: 0, y: 0.5, width: 1, height: 0.5))
        let smaller = PhotoEdit.resizeCrop(crop, corner: .se, dx: -0.1, dy: -0.1, frameWidth: 1600, frameHeight: 900, ratio: 1)
        XCTAssertEqual(smaller.width * 1600 / (smaller.height * 900), 1, accuracy: 1e-6)
        XCTAssertEqual(smaller.x, crop.x, accuracy: 1e-6)
        XCTAssertEqual(smaller.y, crop.y, accuracy: 1e-6)
        let free = PhotoEdit.resizeCrop(.full, corner: .nw, dx: 0.2, dy: 0.1, frameWidth: 1600, frameHeight: 900, ratio: nil)
        XCTAssertEqual(free.x, 0.2, accuracy: 1e-6)
        XCTAssertEqual(free.y, 0.1, accuracy: 1e-6)
        XCTAssertEqual(free.width, 0.8, accuracy: 1e-6)
        XCTAssertEqual(free.height, 0.9, accuracy: 1e-6)
    }

    func testAdjustmentsAndFiltersChangePixelsScaleWithStrengthAndLeaveTheOriginalAlone() {
        func with(_ change: (inout PhotoEdit) -> Void) -> PhotoEdit {
            var edit = PhotoEdit.original
            change(&edit)
            return edit
        }
        XCTAssertEqual(original.editPixel(120, 130, 140), [120, 130, 140])
        XCTAssertGreaterThan(with { $0.brightness = 0.5 }.editPixel(120, 130, 140)[0], 120)
        XCTAssertLessThan(with { $0.brightness = -0.5 }.editPixel(120, 130, 140)[0], 120)
        let contrast = with { $0.contrast = 0.5 }.editPixel(200, 60, 128)
        XCTAssertGreaterThan(contrast[0], 200)
        XCTAssertLessThan(contrast[1], 60)
        let muted = with { $0.saturation = -1 }.editPixel(200, 60, 60)
        XCTAssertLessThanOrEqual(abs(muted[0] - muted[1]), 1)
        let warm = with { $0.warmth = 1 }.editPixel(120, 130, 140)
        XCTAssertGreaterThan(warm[0], 120)
        XCTAssertLessThan(warm[2], 140)

        let mono = with { $0.filter = .mono; $0.filterStrength = 1 }.editPixel(200, 60, 30)
        XCTAssertEqual(mono[0], mono[1])
        XCTAssertEqual(mono[1], mono[2])
        let half = with { $0.filter = .mono; $0.filterStrength = 0.5 }.editPixel(200, 60, 30)
        XCTAssertLessThan(half[0], 200)
        XCTAssertGreaterThan(half[0], mono[0])
        XCTAssertEqual(with { $0.filter = .mono; $0.filterStrength = 0 }.editPixel(200, 60, 30), [200, 60, 30])
        for filter in [PhotoFilter.vivid, .warm, .cool, .faded, .vintage] {
            XCTAssertNotEqual(with { $0.filter = filter; $0.filterStrength = 1 }.editPixel(200, 60, 30), [200, 60, 30])
        }
        XCTAssertGreaterThan(with { $0.filter = .cool; $0.filterStrength = 1 }.editPixel(10, 20, 30)[2], 30)
    }

    /// The composed colour matrices give exactly the web's step-by-step numbers.
    func testTheComposedColourMatricesMatchTheWebStepByStep() {
        func clamp(_ v: Double) -> Double { min(255, max(0, v)) }
        func luma(_ p: [Double]) -> Double { 0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2] }
        func saturate(_ p: [Double], _ a: Double) -> [Double] { let l = luma(p); return p.map { l + ($0 - l) * a } }
        func contrast(_ p: [Double], _ f: Double) -> [Double] { p.map { ($0 - 128) * f + 128 } }
        let web: [PhotoFilter: ([Double]) -> [Double]] = [
            .vivid: { contrast(saturate($0, 1.45), 1.12) },
            .warm: { saturate([$0[0] + 22, $0[1] + 6, $0[2] - 22], 1.08) },
            .cool: { [$0[0] - 18, $0[1] + 2, $0[2] + 24] },
            .faded: { let s = saturate($0, 0.65); return [36 + s[0] * 0.8, 36 + s[1] * 0.8, 40 + s[2] * 0.78] },
            .mono: { let l = (luma($0) - 128) * 1.08 + 128; return [l, l, l] },
            .vintage: { [0.393 * $0[0] + 0.769 * $0[1] + 0.189 * $0[2], 0.349 * $0[0] + 0.686 * $0[1] + 0.168 * $0[2],
                         0.272 * $0[0] + 0.534 * $0[1] + 0.131 * $0[2]] },
        ]
        let pixel = [200.0, 60, 30]
        for (filter, expected) in web {
            let ours = PhotoEdit.filterAffine(filter).apply(pixel)
            for (a, b) in zip(ours, expected(pixel)) { XCTAssertEqual(a, b, accuracy: 1e-9, "\(filter)") }
        }
        var edit = PhotoEdit.original
        edit.brightness = 0.1; edit.contrast = -0.3; edit.saturation = 0.2; edit.warmth = 0.25
        var step = [120.0, 130, 140].map { $0 + 10 }
        step = contrast(step, 1 + -0.3 * 0.8)
        step = saturate(step, 1.2)
        step = [step[0] + 10, step[1] + 2, step[2] - 10]
        for (a, b) in zip(edit.adjustmentAffine!.apply([120, 130, 140]), step) { XCTAssertEqual(a, b, accuracy: 1e-9) }
        XCTAssertNil(PhotoEdit.original.adjustmentAffine)
        // Adjust, clamp, filter, clamp, mix: the web's rounding.
        edit.filter = .vivid; edit.filterStrength = 0.6
        let adjusted = step.map(clamp)
        let filtered = web[.vivid]!(adjusted).map(clamp)
        let mixed = (0..<3).map { Int((adjusted[$0] + (filtered[$0] - adjusted[$0]) * 0.6 + 0.5).rounded(.down)) }
        XCTAssertEqual(edit.editPixel(120, 130, 140), mixed)
    }

    func testOnlyRealChangesCountAsAnEdit() {
        XCTAssertTrue(original.isOriginal)
        XCTAssertTrue(PhotoEdit.isOriginal(nil))
        var straightened = original
        straightened.straighten = 2
        XCTAssertTrue(straightened.changesGeometry)
        var noFilter = original
        noFilter.filter = .mono
        noFilter.filterStrength = 0
        XCTAssertFalse(noFilter.changesColour)
        XCTAssertTrue(original.withAspect(.free, width: 300, height: 200).isOriginal)
        XCTAssertFalse(original.withAspect(.square, width: 300, height: 200).isOriginal)
        XCTAssertEqual(original.withAspect(.square, width: 1200, height: 900).cropPixels(width: 1200, height: 900).width, 900)
    }

    /// Reset and re-editing never stack edits: the composer keeps the original and the saved settings.
    func testTheKeptOriginalKnowsWhenDoneChangesNothing() throws {
        let origin = PhotoEditOrigin(source: Data([1, 2, 3]))
        XCTAssertFalse(origin.needsWork(nil))
        XCTAssertFalse(origin.needsWork(.original))
        var mono = PhotoEdit.original
        mono.filter = .mono
        XCTAssertTrue(origin.needsWork(mono))
        let edited = PhotoEditOrigin(source: origin.source, edit: mono)
        XCTAssertFalse(edited.needsWork(mono))
        XCTAssertTrue(edited.needsWork(nil), "Reset: back to the original")
        // The settings survive a round trip (a restored draft keeps them with the attachment).
        let data = try JSONEncoder().encode(mono)
        XCTAssertEqual(try JSONDecoder().decode(PhotoEdit.self, from: data), mono)
    }
}
