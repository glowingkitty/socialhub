// The private profile people share by QR (docs/specs/private-profile.md): the shape mapping
// between the core's decrypted `shared` object and the add-contact draft, the demo's stand-in
// for fixture people, your own shared messengers (`profile` / `profile_shared_set`), and the
// "where you met" preference for an event or space right where you are.
//
// Pure presentation mapping, like the web's contact-map.ts: fetching, decryption, validation and
// keys are the shared Rust core's (`private_profile_fetch`, `profile_shared_set`).
//
// Web counterparts: frontend/src/lib/backend/contact-map.ts (sharedToDraft),
// frontend/src/lib/components/OwnSharedProfile.tsx (toLinked, toCore, store),
// frontend/src/lib/pages/AddContactPage.tsx (prefillFromPerson, prefillFromQr),
// frontend/src/lib/components/PlacePicker.tsx (GATHERING_RADIUS_M, metres)
import Foundation

public enum PrivateProfile {
    /// `LinkedAccount.via` of what the person shared in their encrypted private profile: About
    /// me shows it without the lock (only your own additions get one).
    public static let sharedVia = "shared"

    /// A prefilled new contact: the draft, its photo (stored on Save) and the person to link.
    public struct Prefill: Equatable, Sendable {
        public var personId: String?
        public var name: String
        public var draft: ContactDraft
        public var photo: Data?
        public init(personId: String?, name: String, draft: ContactDraft, photo: Data? = nil) {
            self.personId = personId; self.name = name; self.draft = draft; self.photo = photo
        }
    }

    // MARK: Decrypted profile → draft

    /// One core account (`{platform, raw, id?, kind?, href?, label?, handle?, phone?, note?}`).
    static func account(_ json: JSONValue, id fallback: String, addedAt: String, via: String) -> LinkedAccount? {
        guard let stored = json["platform"].string.flatMap(ContactPlatform.init(rawValue:)),
              let raw = json["raw"].string else { return nil }
        // Bluesky, Mastodon, LinkedIn and TikTok are stored as `link` with their kind (`coreAccount`).
        let kind = json["kind"].string ?? ""
        let platform = stored == .link ? ContactLinks.socialProfilePlatform(kind) ?? .link : stored
        return LinkedAccount(id: json["id"].text ?? fallback, platform: platform, kind: kind,
                             raw: raw, href: json["href"].text, label: json["label"].text ?? raw,
                             handle: json["handle"].text, phone: json["phone"].text, note: json["note"].text,
                             addedAt: addedAt, via: via)
    }

    static func point(_ json: JSONValue) -> GeoPoint? {
        if let latitude = json["latitude"].double, let longitude = json["longitude"].double {
            return GeoPoint(latitude: latitude, longitude: longitude)
        }
        if let lat = json["lat_e6"].double, let lon = json["lon_e6"].double {
            return GeoPoint(latitude: lat / 1e6, longitude: lon / 1e6)
        }
        return nil
    }

    /// The photo bytes of `photo` (base64, a data URL or `{"mime","data"}`).
    static func photo(_ json: JSONValue) -> Data? {
        guard var text = json.string ?? json["data"].string, !text.isEmpty else { return nil }
        if text.hasPrefix("data:"), let comma = text.firstIndex(of: ",") { text = String(text[text.index(after: comma)...]) }
        // Base64url and missing padding are accepted as well.
        text = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        return Data(base64Encoded: text, options: .ignoreUnknownCharacters)
    }

    /// A decrypted private profile (what someone shares by QR) → the new contact's prefill
    /// (web `sharedToDraft`). Every account is marked shared; phone and email arrive as
    /// tel:/mailto: link accounts.
    public static func draft(from shared: JSONValue, now: Date = Date()) -> (draft: ContactDraft, photo: Data?) {
        let added = ContactBook.isoNow(now)
        var draft = ContactDraft()
        draft.accounts = (shared["accounts"].array ?? []).enumerated().compactMap { index, item in
            account(item, id: "shared-\(index)-\(item["platform"].string ?? "")", addedAt: added, via: sharedVia)
        }
        for (kind, value) in [("tel", shared["phone"].text), ("mailto", shared["email"].text)] {
            guard let value else { continue }
            let compact = value.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
            if let parsed = ContactLinks.parse("\(kind):\(compact)"), parsed.href != nil {
                draft.accounts.append(parsed.linkedAccount(id: "shared-\(kind)", addedAt: added, via: sharedVia))
            }
        }
        let city = shared["home_city"]["name"].text ?? shared["home_city"]["label"].text
        if let city {
            draft.homeCities = [city]
            if let point = point(shared["home_city"]) { draft.homeCityPoints[city] = point }
        }
        let home = shared["home_address"]
        if home.object != nil {
            let point = point(home)
            draft.homeAddress = HomeAddress(label: home["label"].string ?? "", street: home["street"].text,
                                            housenumber: home["housenumber"].text, postcode: home["postcode"].text,
                                            city: home["city"].text, country: home["country"].text,
                                            latitude: point?.latitude, longitude: point?.longitude, source: "typed")
        }
        draft.name = shared["name"].text ?? shared["username"].text ?? ""
        return (draft, photo(shared["photo"]))
    }

    /// A scanned connection code with its decrypted profile (nil: no `k`, or the fetch failed)
    /// → the prefill (web `prefillFromQr`). The record links to the owner's profile.
    public static func prefill(code: ConnectionQR.Code, personId: String?, shared: JSONValue?, now: Date = Date()) -> Prefill {
        let mapped = shared.map { draft(from: $0, now: now) }
        var next = mapped?.draft ?? ContactDraft()
        let name = next.name.isEmpty ? (code.username.isEmpty ? L10n.Onboarding.someoneNearby : code.username) : next.name
        next.name = name
        if let personId { next.accounts.insert(PrivateMessengers.profileLinkAccount(personId, now: now), at: 0) }
        return Prefill(personId: personId, name: name, draft: next, photo: mapped?.photo)
    }

    /// The fixtures demo: what a fixture person shares, as the scanned private profile (web
    /// `prefillFromPerson`): name, photo, `<handle>.01` on Signal and `<handle>@example.test`
    /// marked shared, and the home city.
    public static func fixturePrefill(_ person: Person, photo: Data?, now: Date = Date(),
                                      makeId: () -> String = { UUID().uuidString.lowercased() }) -> Prefill {
        let added = ContactBook.isoNow(now)
        let handle = person.handle.hasPrefix("@") ? String(person.handle.dropFirst()) : person.handle
        var draft = ContactDraft()
        draft.name = person.name
        draft.accounts = [PrivateMessengers.profileLinkAccount(person.id, now: now)]
        if case .account(let signal) = ContactLinks.typedAccount(.signal, "\(handle).01") {
            draft.accounts.append(signal.linkedAccount(id: makeId(), addedAt: added, via: sharedVia))
        }
        if let email = ContactLinks.parse("mailto:\(handle)@example.test") {
            draft.accounts.append(email.linkedAccount(id: makeId(), addedAt: added, via: sharedVia))
        }
        let city = person.homeCity ?? person.location
        if !city.isEmpty {
            draft.homeCities = [[city, person.country ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")]
        }
        return Prefill(personId: person.id, name: person.name, draft: draft, photo: photo)
    }

    // MARK: Your own shared profile

    /// Your shared messengers as a draft, so the private-messenger editor works on them
    /// (web OwnSharedProfile `draft`).
    public static func ownDraft(_ shared: JSONValue) -> ContactDraft {
        var draft = ContactDraft()
        draft.phone = shared["phone"].string ?? ""
        draft.email = shared["email"].string ?? ""
        draft.accounts = (shared["accounts"].array ?? []).enumerated().compactMap { index, item in
            account(item, id: "own-\(index)", addedAt: "", via: "typed")
        }
        return draft
    }

    /// Your shared entries (no lock: they are what you share).
    public static func ownEntries(_ shared: JSONValue) -> [PrivateMessengers.Entry] {
        PrivateMessengers.entries(ownDraft(shared))
    }

    /// The core account shape of a linked account (web OwnSharedProfile `toCore`).
    public static func coreAccount(_ account: LinkedAccount) -> JSONValue {
        // Only the keys the core accepts (`contact_model::validate_account`); an extra key such as
        // the local `id` makes the whole save fail with `invalid_account` (web `toCore`).
        // The core knows only its own platforms: Bluesky, Mastodon, LinkedIn and TikTok profiles are
        // stored as `link` with their kind (`LiveContacts`, web `toCore`).
        let platform = ContactLinks.socialProfilePlatform(account.kind) == nil ? account.platform : .link
        var object: [String: JSONValue] = ["platform": .string(platform.rawValue),
                                           "kind": .string(account.kind), "raw": .string(account.raw),
                                           "label": .string(account.label)]
        if let href = account.href { object["href"] = .string(href) }
        if let handle = account.handle { object["handle"] = .string(handle) }
        if let phone = account.phone { object["phone"] = .string(phone) }
        return .object(object)
    }

    /// The `shared` object to store after an edit: everything else kept, messengers, phone and
    /// email from the edited draft (`null` drops a field; web OwnSharedProfile `store`).
    public static func sharedObject(_ base: JSONValue, with draft: ContactDraft) -> JSONValue {
        var object = base.object ?? [:]
        object["accounts"] = .array(draft.accounts.map(coreAccount))
        let phone = ContactLinks.trimmed(draft.phone)
        let email = ContactLinks.trimmed(draft.email ?? "")
        object["phone"] = phone.isEmpty ? .null : .string(phone)
        object["email"] = email.isEmpty ? .null : .string(email)
        return .object(object)
    }

    // MARK: Where you met

    /// Events and spaces within this distance are preferred over map places.
    public static let gatheringRadius = 300.0

    /// Great-circle distance in metres (web PlacePicker `metres`).
    public static func metres(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let rad = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * rad
        let dLon = (b.longitude - a.longitude) * rad
        let h = pow(sin(dLat / 2), 2) + cos(a.latitude * rad) * cos(b.latitude * rad) * pow(sin(dLon / 2), 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }

    /// Events are suggested from this long before they start until this long after they end
    /// (web `EVENT_RELEVANCE_MARGIN_MS`).
    public static let eventRelevanceMargin: TimeInterval = 2 * 60 * 60
    /// An event without an end time is assumed to last 3 hours, a typical meetup or evening
    /// (web `ASSUMED_EVENT_DURATION_MS`).
    public static let assumedEventDuration: TimeInterval = 3 * 60 * 60

    /// "40 min" under an hour, else whole hours ("1 h", "2 h").
    private static func span(_ seconds: TimeInterval) -> String {
        seconds < 3600 ? L10n.Places.spanMinutes(count: max(1, Int((seconds / 60).rounded())))
            : L10n.Places.spanHours(count: Int((seconds / 3600).rounded()))
    }

    /// An RFC 3339 instant; a time without an offset is read in this device's time zone.
    static func instant(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        if let date = ItemDates.date(value) { return date }
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm"] {
            if let date = SharedFormatters.date(value, .format(format), locale: Locale(identifier: "en_US_POSIX")) { return date }
        }
        return nil
    }

    /// The picker's label for an event or space at `now` ("Event · now", "Event · starts in 40 min",
    /// "Event · ended 1 h ago", "Space · hackerspace"), or nil while an event is not relevant: more
    /// than 2 h before its start or after its end, or without a readable start time. Times are
    /// RFC 3339 instants with their offset, so they compare correctly in any time zone. Spaces are
    /// never time-limited. Web counterpart: gathering-geo.ts `gatheringLabel`.
    public static func gatheringLabel(_ gathering: GatheringTiming, now: Date) -> String? {
        switch gathering {
        case .space(let kind):
            let kind = kind?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            return kind.isEmpty ? L10n.Places.gatheringSpace : L10n.Places.gatheringSpaceKind(kind: kind)
        case .event(let startsAt, let endsAt):
            guard let start = instant(startsAt) else { return nil }
            let end = instant(endsAt).flatMap { $0 < start ? nil : $0 } ?? start.addingTimeInterval(assumedEventDuration)
            guard now >= start.addingTimeInterval(-eventRelevanceMargin), now <= end.addingTimeInterval(eventRelevanceMargin) else { return nil }
            if now < start {
                let remaining = span(start.timeIntervalSince(now))
                return L10n.Places.gatheringStartsIn(span: remaining)
            }
            if now < end { return L10n.Places.gatheringNow }
            let ago = now.timeIntervalSince(end)
            return ago < 60 ? L10n.Places.gatheringJustEnded : L10n.Places.gatheringEndedAgo(span: span(ago))
        }
    }

    /// The closest event or space within `gatheringRadius` of where you are that is relevant at
    /// `now` (events only around their time), with its label: most likely where you met.
    public static func nearestGathering(to here: GeoPoint, in gatherings: [GatheringPlace], now: Date) -> (place: MeetingPlace, label: String, distance: Double)? {
        var best: (place: MeetingPlace, label: String, distance: Double)?
        for item in gatherings {
            guard let point = item.place.point else { continue }
            let distance = metres(here, point)
            guard distance <= gatheringRadius, distance < (best?.distance ?? .infinity),
                  let label = gatheringLabel(item.gathering, now: now) else { continue }
            best = (item.place, label, distance)
        }
        return best
    }

    /// Two entries closer than this with the same name are one place (web `SAME_PLACE_M`).
    public static let samePlaceRadius: Double = 30

    /// The same place: the same name (ignoring case) within 30 m (web `samePlace`).
    public static func samePlace(_ a: MeetingPlace, _ b: MeetingPlace) -> Bool {
        guard let pa = a.point, let pb = b.point else { return false }
        return a.name.trimmingCharacters(in: .whitespaces).lowercased() == b.name.trimmingCharacters(in: .whitespaces).lowercased()
            && metres(pa, pb) < samePlaceRadius
    }

    /// A space (or event) that is also on the map under its own name is listed once, as the space
    /// or event, filled in with the map venue's address, city and country; the map duplicate's index
    /// is returned so the picker drops it. An event at a venue keeps the venue (web
    /// gathering-geo.ts `mergeGatheringVenue`).
    public static func mergeGatheringVenue(_ gathering: MeetingPlace, into found: [MeetingPlace]) -> (place: MeetingPlace, duplicate: Int?) {
        guard let index = found.firstIndex(where: { samePlace($0, gathering) }) else { return (gathering, nil) }
        let venue = found[index]
        var merged = gathering
        merged.address = gathering.address ?? venue.address
        merged.city = gathering.city ?? venue.city
        merged.country = gathering.country ?? venue.country
        return (merged, index)
    }

    /// Events and spaces as places to pick (web gathering-geo.ts `gatheringPlaces`).
    public static func gatheringPlaces(events: [EventItem], spaces: [SpaceItem], fixtures: DemoFixtures? = nil) -> [GatheringPlace] {
        func place(_ item: some GatheringRecord) -> MeetingPlace {
            let point = Gatherings.point(item, fixtures: fixtures)
            return MeetingPlace(name: item.title, address: item.address, latitude: point.latitude, longitude: point.longitude,
                                source: "nearby")
        }
        return events.map { GatheringPlace(place: place($0), gathering: .event(startsAt: $0.startsAt, endsAt: $0.endsAt)) }
            + spaces.map { GatheringPlace(place: place($0), gathering: .space(kind: $0.category.isEmpty ? nil : $0.category)) }
    }
}

/// An event with its times (RFC 3339) or a space with its kind (e.g. "Hackerspace").
public enum GatheringTiming: Hashable, Sendable {
    case event(startsAt: String?, endsAt: String?)
    case space(kind: String?)
}

/// A place the picker may suggest: the meeting place plus what kind of gathering it is
/// (web `GatheringPlace`).
public struct GatheringPlace: Hashable, Sendable {
    public var place: MeetingPlace
    public var gathering: GatheringTiming
    public init(place: MeetingPlace, gathering: GatheringTiming) {
        self.place = place
        self.gathering = gathering
    }
}
