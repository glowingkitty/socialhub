// The shared place picker in the composer (web frontend/src/lib/post-location.ts and
// tests/flows/posts-place.spec.ts, posts-motion.spec.ts): what a picked place becomes in the post.
import XCTest
@testable import SocialHubKit

final class PostPlacePickTests: XCTestCase {
    private let xhain = MeetingPlace(name: "xHain Hack & Makespace", city: "Berlin", country: "Germany",
                                     latitude: 52.513254, longitude: 13.453748, source: "nearby")

    func testTheWordingFollowsThePurposeAndTheChoicesStayTheSame() {
        XCTAssertEqual(PlacePickerCopy.of(.met).title, "Where did you meet?")
        XCTAssertEqual(PlacePickerCopy.of(.met).add, "Add where you met")
        XCTAssertEqual(PlacePickerCopy.of(.post).title, "Where is this post from?")
        XCTAssertEqual(PlacePickerCopy.of(.post).add, "Find places near me")
        XCTAssertEqual(PlacePickerCopy.of(.post).search, "Search for a place")
        XCTAssertEqual(PlacePickerCopy.of(.post).hint, "Search for a place, or tap the map to set the pin.")
        XCTAssertEqual(PlacePickerCopy.of(.post).map, "Map: tap to set the post's place, or drag the pin")
    }

    func testANearbyVenueIsPostedExactlyWithItsNameAndCity() {
        guard case .exact(let location?) = PostPlacePick.pick(xhain) else { return XCTFail("exact") }
        XCTAssertEqual(location, PostLocation.make(precision: "exact", label: "xHain Hack & Makespace, Berlin",
                                                   latitude: 52.51325, longitude: 13.45375))
        // Without a city (or the same as the name) just the venue.
        var noCity = xhain
        noCity.city = nil
        XCTAssertEqual(PostPlacePick.venueLabel(noCity), "xHain Hack & Makespace")
        XCTAssertEqual(PostPlacePick.venueLabel(MeetingPlace(name: "Berlin", city: "Berlin")), "Berlin")
        // Labels are cut to the core's 120 characters.
        let long = MeetingPlace(name: String(repeating: "a", count: 130), latitude: 1, longitude: 2, source: "search")
        XCTAssertEqual(PostPlacePick.exactLocation(long)?.label.count, 120)
    }

    func testOwnSpotsAreNamedOnThisDeviceAndTypedNamesWaitForASpot() {
        let here = MeetingPlace(name: "Here", latitude: 52.5132, longitude: 13.4537, source: "here")
        XCTAssertEqual(PostPlacePick.pick(here), .nameOnDevice(GeoPoint(latitude: 52.5132, longitude: 13.4537)))
        XCTAssertEqual(PostPlacePick.exactLocation(here, label: "xHain Hack & Makespace, Berlin")?.label, "xHain Hack & Makespace, Berlin")
        XCTAssertEqual(PostPlacePick.pick(MeetingPlace(name: "Drawing circle", source: "typed")), .exact(nil))
        XCTAssertEqual(PostPlacePick.pick(nil), .none)
    }

    func testJustTheCityIsTheCityCentreAndCountryTheCountryCentre() {
        XCTAssertEqual(PostPlacePick.cityLocation("Berlin", centre: GeoPoint(latitude: 52.52, longitude: 13.405)),
                       PostLocation.make(precision: "city", label: "Berlin", latitude: 52.52, longitude: 13.405))
        XCTAssertEqual(PostPlacePick.countryLocation("Germany"),
                       PostLocation.make(precision: "country", label: "Germany", latitude: 51.1657, longitude: 10.4515))
        XCTAssertNil(PostPlacePick.countryLocation("Atlantis"))
        // The picked place's city and country first; the profile's only without a picked spot.
        XCTAssertEqual(PostPlacePick.cityName(place: xhain, profileCity: "Hamburg"), "Berlin")
        XCTAssertEqual(PostPlacePick.cityName(place: nil, profileCity: "Hamburg"), "Hamburg")
        var spotWithoutCity = xhain
        spotWithoutCity.city = nil
        XCTAssertNil(PostPlacePick.cityName(place: spotWithoutCity, profileCity: "Hamburg"), "looked up instead")
        XCTAssertEqual(PostPlacePick.country(place: xhain, profileCountry: "Portugal")?.label, "Germany")
        XCTAssertEqual(PostPlacePick.country(place: nil, profileCountry: "Portugal")?.label, "Portugal")
        var unknownCountry = xhain
        unknownCountry.country = "Atlantis"
        XCTAssertNil(PostPlacePick.country(place: unknownCountry, profileCountry: "Portugal"))
        // A reverse lookup's "City, Country" fills a venue without a city.
        let filled = PostPlacePick.withCity(spotWithoutCity, found: "Berlin, Germany")
        XCTAssertEqual(filled?.city, "Berlin")
        XCTAssertEqual(filled?.country, "Germany")
        XCTAssertNil(PostPlacePick.withCity(spotWithoutCity, found: nil))
    }

    func testDraftsKeepTheLocationAndThePickedPlaceAndOlderDraftsStillRestore() throws {
        let store = PostDraftStore.temporary()
        defer { store.clear() }
        let location = PostPlacePick.exactLocation(xhain)
        let draft = StoredPostDraft(text: "Soldering evening.", audience: "met", location: location, place: xhain,
                                    savedAt: Date(timeIntervalSince1970: 1_800_000_000))
        try store.save(draft)
        let reopened = try XCTUnwrap(PostDraftStore(directory: store.directory).load())
        XCTAssertEqual(reopened, draft)
        XCTAssertNil(reopened.locationChoice)
        let me = Person(id: "me", name: "Me", handle: "@me", location: "Berlin", tagline: "", about: "", avatar: "", cover: "",
                        connected: true, following: false, mutual: 0, interests: [], currentCity: "Berlin", homeCity: "Berlin",
                        country: "Germany", closeFriend: false)
        let grouper = ListGrouper(knownCities: ["berlin": GeoPoint(latitude: 52.52, longitude: 13.405)])
        let restored = reopened.restoredLocation(me: me, grouper: grouper)
        XCTAssertEqual(restored.location, location)
        XCTAssertEqual(restored.place, xhain)
        XCTAssertFalse(restored.needsName)

        // A draft saved before the place picker: its choice, and its spot named again.
        let older = StoredPostDraft(text: "Old", audience: "met", locationChoice: "exact", exactSpot: GeoPoint(latitude: 52.5132, longitude: 13.4537))
        let legacy = older.restoredLocation(me: me, grouper: grouper)
        XCTAssertEqual(legacy.location?.precision, "exact")
        XCTAssertTrue(legacy.needsName)
        XCTAssertNil(legacy.place)
        let json = Data(#"{"text":"Old","audience":"met","locationChoice":"none","media":[],"savedAt":"2026-11-29T10:00:00Z"}"#.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(StoredPostDraft.self, from: json)
        XCTAssertNil(decoded.restoredLocation(me: me, grouper: grouper).location)
    }
}
