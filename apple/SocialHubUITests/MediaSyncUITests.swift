// Media sync (docs/specs/media-sync.md) in the fixture demo: a photo that isn't on this device
// shows "Not available on this device" with "Request from your other device", then "Requested ·
// waiting for your other device", then the photo (the demo's other device answers); an unknown
// sender's photo (a profile-link chat with someone not met) stays blurred with "Tap to download"
// until tapped; Settings → Storage lists auto-download per type and network with the
// defaults, the notes, usage per chat and the largest files, and deletes on this device only; the
// new device's transfer banner at the top of Chats. Demo fixtures: `-SHMediaSyncPreview` (web
// `?media-demo=native`, the same seeds; MediaSyncDemo in the kit). Named screenshots: chat-media-not-available,
// chat-media-requested, chat-media-unknown-sender, settings-storage, chats-media-transfer
// (web states of the same names in frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests/flows/media-sync.spec.ts, frontend/tests/flows/settings-menu.spec.ts
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class MediaSyncUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func openChat(_ app: XCUIApplication, _ id: String) {
        let row = app.buttons["chat-\(id)"]
        waitFor(row)
        row.tap()
        waitFor(any(app, "chat-messages"))
    }

    func testNotAvailableRequestsFromTheOtherDeviceNeverExpired() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHMediaSyncPreview"])
            openChat(app, "lena")
            let notAvailable = any(app, "chat-media-not-available")
            waitFor(notAvailable)
            XCTAssertEqual(notAvailable.label, "Not available on this device")
            XCTAssertFalse(app.staticTexts["Expired"].exists, "kept chat media never says Expired")
            let request = app.buttons["chat-media-request"].firstMatch
            waitFor(request)
            XCTAssertEqual(request.label, "Request from your other device")
            snapshot(app, "\(device)-\(appearance)-chat-media-not-available")
            request.tap()
            let requested = any(app, "chat-media-requested")
            waitFor(requested, timeout: 3)
            XCTAssertEqual(requested.label, "Requested · waiting for your other device")
            snapshot(app, "\(device)-\(appearance)-chat-media-requested")
            // The demo's other device answers: the photo shows and opens.
            XCTAssertTrue(requested.waitForNonExistence(timeout: 10))
            let tile = app.buttons["chat-media-tile-0"].firstMatch
            waitFor(tile)
            tile.tap()
            waitFor(any(app, "chat-media-viewer"))
            app.terminate()
        }
    }

    func testUnknownSenderMediaWaitsForATap() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHMediaSyncPreview"])
            openChat(app, "media-demo-link")
            let tap = app.buttons["chat-media-tap-0"].firstMatch
            waitFor(tap)
            XCTAssertTrue(tap.label.contains("Tap to download"))
            waitFor(app.buttons["chat-media-tap-1"].firstMatch)
            waitFor(app.buttons["voice-download"].firstMatch)
            XCTAssertFalse(app.buttons["chat-media-tile-0"].exists, "nothing downloads by itself")
            snapshot(app, "\(device)-\(appearance)-chat-media-unknown-sender")
            // A tap downloads that one only.
            tap.tap()
            waitFor(app.buttons["chat-media-tile-0"].firstMatch)
            XCTAssertTrue(app.buttons["chat-media-tap-1"].exists)
            app.terminate()
        }
    }

    func testStorageSettingsDefaultsNotesUsageAndDelete() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHMediaSyncPreview"])
            app.buttons["open-menu"].tap()
            waitFor(any(app, "demo-menu"))
            openSettingsGroup(app, "storage")
            // Defaults: voice and photos always; videos and files on Wi-Fi only. One row per type
            // shows it; its Wi-Fi and mobile data switches open in a sheet (toggle trait, "on" is
            // the selected trait).
            let expected: [String: (Bool, Bool, String)] = ["voice": (true, true, "Always"), "photo": (true, true, "Always"),
                                                            "video": (true, false, "Wi-Fi only"), "file": (true, false, "Wi-Fi only")]
            waitFor(app.buttons["auto-download-photo"])
            for (type, values) in expected {
                XCTAssertEqual(app.buttons["auto-download-\(type)"].value as? String, values.2, type)
            }
            app.buttons["auto-download-video"].tap()
            waitFor(any(app, "auto-download-video-wifi"))
            XCTAssertTrue(any(app, "auto-download-video-wifi").isSelected)
            // Changing one keeps it.
            let videoCellular = any(app, "auto-download-video-cellular")
            XCTAssertFalse(videoCellular.isSelected)
            XCTAssertEqual(videoCellular.label, "Videos on mobile data")
            videoCellular.tap()
            XCTAssertTrue(videoCellular.isSelected)
            videoCellular.tap()
            XCTAssertFalse(videoCellular.isSelected)
            closeSettingsSheet(app)
            // The rules sit under "Learn more".
            openSettingsSheet(app, "auto-download-more")
            XCTAssertEqual(any(app, "storage-big-file-note").label, "Files over 100 MB always wait for a tap.")
            XCTAssertEqual(any(app, "storage-unknown-note").label, "Media from people you haven’t accepted never downloads by itself.")
            XCTAssertEqual(any(app, "storage-choices-note").label, "These choices are for this device.")
            closeSettingsSheet(app)

            waitFor(app.buttons["storage-by-chat-row"])
            snapshot(app, "\(device)-\(appearance)-settings-storage")
            openSettingsSheet(app, "storage-by-chat-row")
            let total = any(app, "storage-total")
            waitFor(total)
            XCTAssertTrue(total.label.hasSuffix("used by 5 files"), total.label)
            let makers = any(app, "storage-chat-makers")
            waitFor(makers)
            XCTAssertTrue(makers.label.contains("2 files"), makers.label)
            closeSettingsSheet(app)

            // Delete one file, then a chat's media: this device only (the note says so).
            openSettingsSheet(app, "storage-largest-row")
            let deleteFile = app.buttons["storage-delete-file"].firstMatch
            waitFor(deleteFile)
            let before = app.buttons.matching(identifier: "storage-delete-file").count
            deleteFile.tap()
            waitFor(app.staticTexts["Deleted from this device."])
            closeSettingsSheet(app)
            openSettingsSheet(app, "storage-device-more")
            XCTAssertTrue(any(app, "storage-delete-note").label.contains("only frees space on this device"))
            closeSettingsSheet(app)
            openSettingsSheet(app, "storage-by-chat-row")
            let deleteChat = app.buttons["storage-delete-chat-makers"].firstMatch
            waitFor(deleteChat)
            deleteChat.tap()
            waitFor(any(app, "storage-confirm-body"))
            XCTAssertTrue(any(app, "storage-confirm-body").label.hasSuffix("leave this device. Messages stay, and other people and your other devices keep their copies."))
            app.buttons["storage-confirm-delete"].tap()
            XCTAssertTrue(any(app, "storage-chat-makers").waitForNonExistence(timeout: 3))
            closeSettingsSheet(app)
            openSettingsSheet(app, "storage-largest-row")
            XCTAssertLessThanOrEqual(app.buttons.matching(identifier: "storage-delete-file").count, before)
            closeSettingsSheet(app)
            app.terminate()
        }
    }

    func testTransferBannerAtTheTopOfChats() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHMediaTransferPreview"])
            let banner = any(app, "media-transfer-banner")
            waitFor(banner)
            XCTAssertEqual(banner.label, "Transferring chats and media from your other device · 34 %")
            snapshot(app, "\(device)-\(appearance)-chats-media-transfer")
            app.terminate()
        }
    }
}
