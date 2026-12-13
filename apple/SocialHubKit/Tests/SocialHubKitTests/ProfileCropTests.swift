// Crop before upload (docs/specs/profile-images.md "Crop before upload"): the same cases as the
// web's frontend/tests/unit/profile-crop.spec.ts.
import XCTest
@testable import SocialHubKit

final class ProfileCropTests: XCTestCase {
    private func rounded(_ r: CropRect) -> [Int] { [r.x, r.y, r.width, r.height].map { Int($0.rounded()) } }

    func testAPictureCropIsTheCentredSquareMovedAndShrunkByFocusAndZoom() {
        XCTAssertEqual(rounded(ProfileCrop.rect(width: 2400, height: 1600, aspect: 1, point: .center)), [400, 0, 1600, 1600])
        XCTAssertEqual(rounded(ProfileCrop.rect(width: 2400, height: 1600, aspect: 1, point: CropPoint(x: 1, y: 0.5, zoom: 2))), [1600, 400, 800, 800])
        XCTAssertEqual(rounded(ProfileCrop.rect(width: 1000, height: 1500, aspect: 1, point: CropPoint(x: 0.5, y: 0, zoom: 1))), [0, 0, 1000, 1000])
    }

    func testPinchKeepsTheSameSourcePointUnderTheMovingMidpoint() {
        let from = CGPoint(x: 0.35, y: 0.4)
        let to = CGPoint(x: 0.35, y: 0.5)
        let result = CropViewportMath.transform(.full, from: from, to: to, scale: 2)
        XCTAssertEqual(result.crop.x, 0.175, accuracy: 1e-9)
        XCTAssertEqual(result.crop.y, 0.15, accuracy: 1e-9)
        XCTAssertEqual(result.crop.width, 0.5)
        XCTAssertNil(result.stretch)

        let panned = CropViewportMath.transform(result.crop, from: to, to: CGPoint(x: 0.45, y: 0.5), scale: 1)
        XCTAssertEqual(panned.crop.x, 0.125, accuracy: 1e-9)
        XCTAssertEqual(panned.crop.y, result.crop.y)
    }

    func testEdgeStretchAlwaysCoversTheFrameAndReversalMovesImmediately() throws {
        let crop = PhotoCrop(x: 0.2, y: 0.25, width: 0.5, height: 0.5)
        let center = CGPoint(x: 0.5, y: 0.5)
        let edge = CropViewportMath.transform(crop, from: center, to: CGPoint(x: 1.5, y: 0.5), scale: 1)
        XCTAssertEqual(edge.crop.x, 0)
        let stretched = try XCTUnwrap(edge.stretch)
        XCTAssertGreaterThan(stretched.width, 0.47)
        XCTAssertLessThan(stretched.width, edge.crop.width)
        XCTAssertGreaterThanOrEqual(stretched.x, 0)
        XCTAssertLessThanOrEqual(stretched.x + stretched.width, 1)
        let reverse = CropViewportMath.transform(edge.crop, from: center, to: CGPoint(x: 0.45, y: 0.5), scale: 1)
        XCTAssertEqual(reverse.crop.x, 0.025, accuracy: 1e-9)
        XCTAssertNil(reverse.stretch)

        let zoomedOut = CropViewportMath.transform(crop, from: center, to: center, scale: 0.1)
        XCTAssertEqual(zoomedOut.crop, .full)
        let zoomedIn = CropViewportMath.transform(crop, from: center, to: center, scale: 20)
        XCTAssertEqual(zoomedIn.crop.width, 0.25)
    }

    func testNormalizedFaceBoundsDetermineTheSquareCrop() {
        let face = CropRect(x: 0.75, y: 0.43, width: 0.1, height: 0.24)
        let point = ProfileCrop.aroundFace(width: 2000, height: 1000, normalized: face)
        let rect = ProfileCrop.rect(width: 2000, height: 1000, aspect: 1, point: point)
        XCTAssertEqual(rect.width, 480, accuracy: 0.1)
        XCTAssertEqual(rect.x + rect.width / 2, 1600, accuracy: 1)
        XCTAssertEqual(rect.y + rect.height / 2, 550, accuracy: 1)
    }

    func testABackgroundCropHasTheHeaderAspect() {
        XCTAssertEqual(ProfileCrop.headerAspect, 390.0 / 247.0, accuracy: 1e-9)
        XCTAssertEqual(CropShape.header.aspect, ProfileCrop.headerAspect)
        let wide = ProfileCrop.rect(width: 4000, height: 1000, aspect: ProfileCrop.headerAspect, point: .center)
        XCTAssertEqual(wide.height, 1000, accuracy: 1e-6)
        XCTAssertEqual(wide.width / wide.height, ProfileCrop.headerAspect, accuracy: 1e-6)
        let zoomed = ProfileCrop.rect(width: 2400, height: 1600, aspect: ProfileCrop.headerAspect, point: CropPoint(x: 0.5, y: 0, zoom: 1.5))
        XCTAssertEqual(rounded(zoomed), [400, 0, 1600, 1013])
    }

    func testWholePicturesNeedNoCut() {
        XCTAssertTrue(ProfileCrop.isWhole(width: 1000, height: 1000, aspect: 1, point: .center))
        XCTAssertFalse(ProfileCrop.isWhole(width: 1000, height: 1000, aspect: 1, point: CropPoint(x: 0.5, y: 0.5, zoom: 1.2)))
        XCTAssertFalse(ProfileCrop.isWhole(width: 1200, height: 1000, aspect: 1, point: .center))
        XCTAssertTrue(ProfileCrop.isWhole(width: 2048, height: 1297, aspect: ProfileCrop.headerAspect, point: .center))
        // Full screen of an older background: cut to its header crop; a new one is shown as it is.
        XCTAssertNil(ProfileCrop.displayRect(width: 2048, height: 1297, shape: .header))
        let legacy = ProfileCrop.displayRect(width: 1600, height: 1200, shape: .header, point: CropPoint(x: 0.2, y: 0.8, zoom: 2))
        XCTAssertNotNil(legacy)
        XCTAssertEqual(legacy!.width / legacy!.height, ProfileCrop.headerAspect, accuracy: 1e-6)
        // An older, uncropped picture: the centred square the circle shows.
        XCTAssertEqual(rounded(ProfileCrop.displayRect(width: 1280, height: 960, shape: .picture)!), [160, 0, 960, 960])
    }

    func testOutputSizesFollowTheCropAndAreNeverUpscaled() {
        XCTAssertEqual(ProfileCrop.croppedSize(CropRect(x: 0, y: 0, width: 3200, height: 2026), longEdge: 2048), PixelSize(width: 2048, height: 1297))
        XCTAssertEqual(ProfileCrop.croppedSize(CropRect(x: 0, y: 0, width: 800, height: 800), longEdge: 2048), PixelSize(width: 800, height: 800))
        let squares = ProfileCrop.pictureSizes(side: 800)
        XCTAssertEqual(squares[.small], PixelSize(width: 160, height: 160))
        XCTAssertEqual(squares[.medium], PixelSize(width: 800, height: 800), "medium ≈1024, never upscaled")
        XCTAssertEqual(squares[.large], PixelSize(width: 800, height: 800))
        // A 2400 × 1600 background at 150 % from the top: header 1600 × 1013, card ≈1024 high but
        // never upscaled: 1600 × 1013 (web flow spec).
        let crop = ProfileCrop.rect(width: 2400, height: 1600, aspect: ProfileCrop.headerAspect, point: CropPoint(x: 0.5, y: 0, zoom: 1.5))
        let sizes = ProfileCrop.backgroundSizes(crop)
        XCTAssertEqual(sizes.header, PixelSize(width: 1600, height: 1013))
        XCTAssertEqual(sizes.card, PixelSize(width: 1600, height: 1013))
    }

    func testTheEditorLayoutShowsExactlyTheCropAndDragsFollowTheFinger() {
        let natural = (width: 2400.0, height: 1600.0)
        let frame = (width: 300.0, height: 300.0)
        let point = CropPoint(x: 1, y: 0.5, zoom: 2)
        let layout = ProfileCrop.layout(natural: natural, frame: frame, point: point)
        let r = ProfileCrop.rect(width: natural.width, height: natural.height, aspect: 1, point: point)
        let scale = frame.width / r.width
        XCTAssertEqual(layout.image.x + r.x * scale, 0, accuracy: 1e-9)
        XCTAssertEqual(layout.image.y + r.y * scale, 0, accuracy: 1e-9)
        XCTAssertEqual(layout.image.width, 900, accuracy: 1e-9)
        XCTAssertEqual(layout.travel.x, 600, accuracy: 1e-9)
        XCTAssertEqual(layout.travel.y, 300, accuracy: 1e-9)
        // Dragging the picture 60 pt to the right moves the crop left by 60 / 600.
        let moved = ProfileCrop.moved(point, dx: 60, dy: 0, natural: natural, frame: frame)
        XCTAssertEqual(moved.x, 0.9, accuracy: 1e-9)
        // The editor frame: the largest frame of the aspect inside the stage, with its margin.
        let f = ProfileCrop.frame(in: (width: 390, height: 400), aspect: ProfileCrop.headerAspect)
        XCTAssertEqual(f.width, 390 * 0.84, accuracy: 1e-9)
        XCTAssertEqual(f.width / f.height, ProfileCrop.headerAspect, accuracy: 1e-9)
    }

    func testEditorCopyMatchesTheWeb() {
        XCTAssertEqual(ProfileCrop.label(.picture, kind: .private), "Crop your private photo")
        XCTAssertEqual(ProfileCrop.label(.header, kind: .public), "Crop your public background")
        XCTAssertEqual(ProfileCrop.zoomLabel(.header, kind: .private), "Crop your private background zoom")
        XCTAssertEqual(ProfileCrop.describe(.center), #"{"x":0.5,"y":0.5,"zoom":1}"#)
        XCTAssertEqual(ProfileCrop.describe(CropPoint(x: 0.12345, y: 0, zoom: 2.5)), #"{"x":0.123,"y":0,"zoom":2.5}"#)
    }
}
