// Post places (owner request, 29 Nov 2026): an exact spot is named on the device (venue and
// city), tapping a post's place opens the Posts map there with that post's pin highlighted, and
// the pinned latest own post links to the older ones on the own profile. Named screenshots match
// the web reference states in frontend/scripts/apple-reference.mjs (post-place-map-focus,
// posts-older-own-link).
//
// Web counterparts: frontend/tests/flows/posts-place.spec.ts, apple-reference.mjs.
import XCTest

final class PostPlaceUITests: SocialHubUITestCase {
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        for _ in 0..<12 where !(target.exists && target.isHittable) { app.swipeUp() }
    }

    func testAnExactSpotIsNamedOnThisDeviceAsTheVenueAndItsCity() {
        // A fixed spot and synthetic lookup results (a street, and the hackerspace 7 m away).
        let app = launch(section: "posts", extra: ["-SHTestSpot", "52.5132,13.4537", "-SHTestPlaces"])
        let field = element(app, "post-text-input")
        waitFor(field)
        typeText(into: field, "Soldering evening.")
        app.buttons["post-location"].tap()
        let exact = app.buttons["location-exact"]
        waitFor(exact)
        XCTAssertEqual(exact.label, "Use my current location")
        exact.tap()
        let chip = app.buttons["post-location-chip"]
        waitFor(chip)
        XCTAssertEqual(chip.label, "Remove location xHain Hack & Makespace, Berlin")
        XCTAssertFalse(app.staticTexts["Exact spot"].exists)
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Exact spot'")).firstMatch.exists)
    }

    func testWithoutANamedPlaceTheSpotIsTheNearestKnownCity() {
        // No lookup results (offline): the nearest known city.
        let app = launch(section: "posts", extra: ["-SHTestSpot", "52.5132,13.4537"])
        let field = element(app, "post-text-input")
        waitFor(field)
        typeText(into: field, "Out for a walk.")
        app.buttons["post-location"].tap()
        app.buttons["location-exact"].tap()
        let chip = app.buttons["post-location-chip"]
        waitFor(chip)
        XCTAssertEqual(chip.label, "Remove location Berlin")
    }

    func testTappingAPostsPlaceOpensThePostsMapThereWithThatPostHighlighted() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let author = app.buttons["post-author-craft-night"]
            reveal(app, author)
            waitFor(author)
            XCTAssertTrue(author.label.contains("Shared from xHain Hack & Makespace"), author.label)
            // The place by touch: the underlined place in the author row.
            let place = app.buttons["post-location-craft-night"]
            waitFor(place)
            XCTAssertEqual(place.label, "Show xHain Hack & Makespace on the map")
            place.tap()
            let map = element(app, "posts-map")
            waitFor(map)
            let pin = app.buttons["map-pin-craft-night"]
            waitFor(pin)
            XCTAssertTrue(pin.isSelected)
            XCTAssertTrue(pin.isHittable)
            // Centred close up on the spot: the highlighted pin sits near the middle of the map.
            let frame = map.frame
            XCTAssertLessThan(abs(pin.frame.midX - frame.midX), frame.width * 0.25)
            XCTAssertLessThan(abs(pin.frame.midY - frame.midY), frame.height * 0.3)
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'map-pin-' AND selected == true")).count, 1)
            snapshot(app, "\(device)-\(appearance)-post-place-map-focus")

            // Closing the map clears the focus: opening it again fits the posts without a highlight.
            app.buttons["toggle-map"].tap()
            XCTAssertTrue(map.waitForNonExistence(timeout: 3))
            app.buttons["toggle-map"].tap()
            waitFor(map)
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'map-pin-' AND selected == true")).count, 0)
            app.terminate()
        }
    }

    func testThePlaceOfAPostOnAProfileOpensThePostsMapToo() {
        let app = launch(section: "posts")
        let author = app.buttons["post-author-craft-night"]
        reveal(app, author)
        author.tap()
        // Marco's profile: his post's place switches to the Posts map, without the profile panel.
        let place = app.buttons.matching(identifier: "post-location-craft-night").firstMatch
        waitFor(place)
        reveal(app, place)
        place.tap()
        waitFor(element(app, "posts-map"))
        XCTAssertTrue(app.buttons["map-pin-craft-night"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["map-pin-craft-night"].isSelected)
    }

    func testShowMyOlderPostsOpensTheOwnProfileAtThePostAfterTheLatestOne() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let pinned = element(app, "latest-own-post")
            waitFor(pinned)
            let link = app.buttons["older-own-posts"]
            waitFor(link)
            XCTAssertEqual(link.label, "Show my older posts")
            // Right-aligned under the pinned post.
            XCTAssertGreaterThan(link.frame.midX, pinned.frame.midX)
            XCTAssertGreaterThanOrEqual(link.frame.minY, element(app, "post-my-workbench-update").frame.maxY)
            snapshot(app, "\(device)-\(appearance)-posts-older-own-link")
            link.tap()
            // The own profile's Posts tab at the next older own post (fixtures' createdAt order,
            // PostPlacesTests), its comments closed.
            let target = element(app, "post-demo-post-balcony-morning")
            waitFor(target)
            XCTAssertTrue(target.isHittable)
            XCTAssertFalse(element(app, "comment-input-demo-post-balcony-morning").exists)
            app.terminate()
        }
    }

    func testTheOlderLinkFollowsTheOwnPostsNotTheSearch() {
        let app = launch(section: "posts")
        waitFor(app.buttons["older-own-posts"])
        // Searching narrows the feed; the link follows the own posts (web PostsPage `ownPosts`).
        app.buttons["open-filter"].tap()
        let search = app.textFields["search-posts"]
        waitFor(search)
        typeText(into: search, "labelled the spare tools")
        app.buttons["show-results"].tap()
        waitFor(element(app, "latest-own-post"))
        XCTAssertTrue(app.buttons["older-own-posts"].exists)
    }
}
