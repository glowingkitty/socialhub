// The chat media viewer keeps the app's control style and zooms videos like photos.
// Web: frontend/tests/flows/chat-media.spec.ts. Source guards, because the viewer is SwiftUI in the app target.
import XCTest

final class ChatMediaViewerStyleTests: XCTestCase {
    private func source() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("SocialHub/Sources/Features/Chats/ChatMediaViews.swift")
        return try String(contentsOf: file, encoding: .utf8)
    }

    func testViewerChromeUsesThemeControlColoursNotPlainWhite() throws {
        let chrome = try source().components(separatedBy: "@ViewBuilder private func chrome")[1]
            .components(separatedBy: "private func playbackControls")[0]
        XCTAssertFalse(chrome.contains("Circle().fill(.white)"), "Close must use theme.surface/theme.accent")
        XCTAssertFalse(chrome.contains("Capsule().fill(.white)"), "Save/Share must use theme.surface/theme.accent")
        XCTAssertFalse(chrome.contains("foregroundStyle(.black)"))
        XCTAssertTrue(chrome.contains("background(theme.surface, in: Circle())"))
        XCTAssertEqual(chrome.components(separatedBy: "background(theme.surface, in: Capsule())").count - 1, 2)
    }

    func testVideoPageSharesThePhotoZoomGestures() throws {
        let page = try source().components(separatedBy: "private struct ChatMediaPage")[1]
        // One zoomable() carries pinch, pan, double-tap and tap; the photo and the video both use it.
        XCTAssertEqual(page.components(separatedBy: ".through { zoomable($0, proxy.size) }").count - 1, 2)
        XCTAssertEqual(page.components(separatedBy: "MagnifyGesture()").count - 1, 1)
        let video = page.components(separatedBy: "item?.kind == .video, let player")[1]
            .components(separatedBy: "} else if let image")[0]
        XCTAssertTrue(video.contains(".scaleEffect(scale * pinch)"))
    }
}
