import Foundation
import XCTest
@testable import SocialHubKit

final class SVGAttachmentTests: XCTestCase {
    func testKeepsDrawingAndDropsActiveContentAndExternalReferences() throws {
        let input = Data("""
        <svg xmlns="http://www.w3.org/2000/svg" width="320" height="160" onload="unsupported">
          <script>synthetic marker</script>
          <image href="https://invalid.example/svg-preview-marker.png"/>
          <foreignObject><p>foreign marker</p></foreignObject>
          <rect width="320" height="160" fill="#227abb"/>
          <rect width="12" height="12" fill="url(https://invalid.example/paint)"/>
        </svg>
        """.utf8)
        let result = String(decoding: try SVGAttachment.sanitize(input), as: UTF8.self)
        XCTAssertTrue(result.contains("<rect"))
        XCTAssertTrue(result.contains("#227abb"))
        XCTAssertFalse(result.contains("onload"))
        XCTAssertFalse(result.contains("script"))
        XCTAssertFalse(result.contains("invalid.example"))
        XCTAssertFalse(result.contains("foreign marker"))
    }

    func testRejectsDoctypeAndBoundsCanvas() throws {
        let doctype = Data("<!DOCTYPE svg><svg xmlns=\"http://www.w3.org/2000/svg\"/>".utf8)
        XCTAssertThrowsError(try SVGAttachment.sanitize(doctype))
        let oversized = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100000\" height=\"50000\"/>".utf8)
        let result = String(decoding: try SVGAttachment.sanitize(oversized), as: UTF8.self)
        XCTAssertTrue(result.contains("width=\"2560\""))
        XCTAssertTrue(result.contains("height=\"1280\""))
    }

    func testFilePreviewAndFullFileAreBothRequiredBeforeAck() {
        XCTAssertEqual(MediaSyncLogic.neededParts(.file, thumbnail: true), [.thumb, .full])
        XCTAssertEqual(MediaSyncLogic.neededParts(.file), [.full])
    }
}
