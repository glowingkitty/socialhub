// The app has one bottom sheet (Design/BottomSheet.swift). A native sheet or a second
// implementation fails here.
import XCTest

final class SharedSheetGuardTests: XCTestCase {
    func testNoOtherBottomSheetsInTheApp() throws {
        var apple = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { apple.deleteLastPathComponent() }
        let sources = apple.appendingPathComponent("SocialHub/Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        // A system confirmation of a destructive action is not a sheet of ours.
        let allowed = ["ProfileLinkSettingsView.swift": "confirmationDialog"]
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for banned in [".sheet(", "presentationDetents", "confirmationDialog"] where text.contains(banned) {
                XCTAssertEqual(allowed[file.lastPathComponent], banned,
                               "\(file.lastPathComponent) uses \(banned): use BottomSheet")
            }
        }
    }
}
