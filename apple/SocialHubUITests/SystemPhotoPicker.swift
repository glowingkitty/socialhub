// The system photo picker (PHPicker) as the UI tests drive it (owner, 22 Dec 2026;
// scripts/ci/core-e2e.json). It runs out of process; its grid is reachable through the app on
// current iOS. CI may put a generated fixture photo into the simulator's library first
// (.github/simulator_photos.py), the newest photo; the Simulator's own sample photos carry an
// older year in their label ("Photo, 5 December, 11:20" vs "Photo, 30 March 2018, …").
#if os(iOS)
import XCTest

extension XCUIApplication {
    func pickNewestLibraryPhoto(file: StaticString = #filePath, line: UInt = #line) {
        let year = try! NSRegularExpression(pattern: "\\b(19|20)[0-9]{2}\\b")
        let photos = images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'"))
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 30),
                      "the system photo picker shows no photo:\n\(debugDescription)", file: file, line: line)
        let all = photos.allElementsBoundByIndex
        let recent = all.filter { year.firstMatch(in: $0.label, range: NSRange($0.label.startIndex..., in: $0.label)) == nil }
        // The simulator's sample library is all dated (2009–2018), so `recent` is usually empty; the
        // last of `all` can sit below the fold and stay not hittable (iOS Tier 1, 22 Dec 2026).
        // Any visible photo proves the pick, so take the newest one that can be tapped.
        let candidates = recent.isEmpty ? all : recent
        guard let photo = candidates.last(where: { $0.isHittable }) ?? candidates.first
        else { return XCTFail("no photo to pick", file: file, line: line) }
        // The picker runs in its own process; a tap on the element can be refused as not
        // hittable while the grid settles, so tap where the photo is drawn.
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // Several can be chosen: the picker then needs its confirm button. Never the composer's
        // own + (also labelled "Add"), which sits under the picker sheet.
        let confirm = buttons.matching(NSPredicate(
            format: "(label == 'Add' OR label == 'Done') AND NOT (identifier IN %@)", ["post-more", "chat-add"])).firstMatch
        if confirm.waitForExistence(timeout: 3), confirm.isHittable { confirm.tap() }
    }
}
#endif
