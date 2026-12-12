// The one place picker (owner request, 29 Nov 2026): "Where did you meet?" when adding a contact
// and "Where is this post from?" in the post composer use the same lookups, map and choices; only
// the wording differs (`PlacePickerCopy`). A place picked for a post becomes its location here:
// - a venue or a search result: exact, labelled "Venue, City";
// - your own spot or a pin set on the map: exact, named on this device first (PostPlaces.swift);
// - "Just the city": the city's centre, never the picked spot; "Country": the country's centre.
// Only the chosen location goes into the post.
//
// Web counterparts: frontend/src/lib/post-location.ts (venueLabel, exactLocation, cityLocation,
// countryLocation), frontend/src/lib/components/PlacePicker.tsx (COPY), PostComposer.tsx
// (choosePlace, cityName, country).
import Foundation

/// What the place picker is for.
public enum PlacePurpose: String, Sendable {
    /// Where you met someone (add contact).
    case met
    /// Where a post is from (composer).
    case post
    /// A place shared into the current conversation.
    case chat
}

/// The picker's wording per purpose (web PlacePicker `COPY`).
public struct PlacePickerCopy: Equatable, Sendable {
    public var title: String
    public var add: String
    public var search: String
    public var hint: String
    public var map: String

    public static func of(_ purpose: PlacePurpose) -> PlacePickerCopy {
        switch purpose {
        case .met:
            return PlacePickerCopy(title: L10n.AddContact.whereDidYouMeet, add: L10n.Places.metAdd, search: L10n.Places.metSearch,
                                   hint: L10n.Places.metHint,
                                   map: L10n.Places.metMap)
        case .chat:
            return PlacePickerCopy(title: L10n.Chats.sharePlace, add: L10n.Chats.sharePlace, search: L10n.Places.postSearch,
                                   hint: L10n.Places.postHint, map: L10n.Places.postMap)
        case .post:
            return PlacePickerCopy(title: L10n.Places.postTitle, add: L10n.Places.postAdd, search: L10n.Places.postSearch,
                                   hint: L10n.Places.postHint,
                                   map: L10n.Places.postMap)
        }
    }
}

public enum PostPlacePick {
    /// The core accepts labels up to 120 characters.
    public static let labelMax = 120
    /// The composer's notes around the picker (web PostComposer).
    public static var needsSpot: String { L10n.Composer.pinHint }
    public static var servicesNote: String { L10n.Places.appleMapsSearch }
    public static var cityNotFound: String { L10n.Composer.cityNotFound }
    public static var findingCity: String { L10n.Composer.findingCity }
    /// Trimmed and cut to 120 characters (web counts code points).
    public static func clip(_ label: String) -> String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: trimmed.unicodeScalars.prefix(labelMax))
        return String(scalars)
    }

    /// "Venue, City" for a picked venue (just the venue when its city is unknown or the same).
    public static func venueLabel(_ place: MeetingPlace) -> String {
        if let city = place.city, !city.isEmpty, city != place.name { return "\(place.name), \(city)" }
        return place.name
    }

    /// Whether the place has a spot (a typed name has none until a suggestion or the map gives one).
    public static func hasSpot(_ place: MeetingPlace?) -> Bool { place?.point != nil }

    /// A venue or a spot as an exact post location, rounded to about 1 m and labelled with its name.
    public static func exactLocation(_ place: MeetingPlace, label: String? = nil) -> PostLocation? {
        guard let latitude = place.latitude, let longitude = place.longitude else { return nil }
        return PostLocation(precision: "exact", label: clip(label ?? venueLabel(place)),
                            latitude: (latitude * 100_000).rounded() / 100_000,
                            longitude: (longitude * 100_000).rounded() / 100_000)
    }

    /// A city-only post location: the city's centre, never the picked spot.
    public static func cityLocation(_ label: String, centre: GeoPoint) -> PostLocation {
        PostLocation(precision: "city", label: clip(label), latitude: centre.latitude, longitude: centre.longitude)
    }

    /// A country-only post location at the country's centre, when this app knows it.
    public static func countryLocation(_ name: String?) -> PostLocation? {
        guard let name, !name.isEmpty, let centre = PostLocations.countryCenters[name.lowercased()] else { return nil }
        return PostLocation(precision: "country", label: name, latitude: centre.latitude, longitude: centre.longitude)
    }

    /// What picking `place` means for the post (web `choosePlace`).
    public enum Pick: Equatable, Sendable {
        /// No place: no location.
        case none
        /// Your own spot or a pin on the map: name it on this device, then `exactLocation(place, label: name)`.
        case nameOnDevice(GeoPoint)
        /// A venue or search result (nil: a typed name without a spot has no location yet).
        case exact(PostLocation?)
    }

    public static func pick(_ place: MeetingPlace?) -> Pick {
        guard let place else { return .none }
        if place.source == "here", let point = place.point { return .nameOnDevice(point) }
        return .exact(exactLocation(place))
    }

    /// "Just the city": the picked place's city, else (without a spot) the profile's city.
    public static func cityName(place: MeetingPlace?, profileCity: String?) -> String? {
        if let city = place?.city, !city.isEmpty { return city }
        return hasSpot(place) ? nil : profileCity
    }

    /// "Country": the picked place's country, else (when it names none) the profile's.
    public static func country(place: MeetingPlace?, profileCountry: String?) -> PostLocation? {
        if let picked = countryLocation(place?.country) { return picked }
        if let name = place?.country, !name.isEmpty { return nil }
        return countryLocation(profileCountry)
    }

    /// "City, Country" from a reverse lookup, split (web `found.split(", ")`).
    public static func splitCity(_ found: String?) -> (city: String, country: String?)? {
        guard let found, !found.isEmpty else { return nil }
        let parts = found.components(separatedBy: ", ")
        guard let city = parts.first, !city.isEmpty else { return nil }
        return (city, parts.count > 1 ? parts[1] : nil)
    }

    /// The picked place with the city (and country) a reverse lookup found.
    public static func withCity(_ place: MeetingPlace, found: String?) -> MeetingPlace? {
        guard let (city, country) = splitCity(found) else { return nil }
        var copy = place
        copy.city = city
        copy.country = place.country ?? country
        return copy
    }
}
