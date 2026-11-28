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
        guard let platform = json["platform"].string.flatMap(ContactPlatform.init(rawValue:)),
              let raw = json["raw"].string else { return nil }
        return LinkedAccount(id: json["id"].text ?? fallback, platform: platform, kind: json["kind"].string ?? "",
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
        let name = next.name.isEmpty ? (code.username.isEmpty ? "Someone nearby" : code.username) : next.name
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
        var object: [String: JSONValue] = ["id": .string(account.id), "platform": .string(account.platform.rawValue),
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

    /// The closest event or space within `gatheringRadius` of where you are: most likely where
    /// you met.
    public static func nearestGathering(to here: GeoPoint, in gatherings: [MeetingPlace]) -> (place: MeetingPlace, distance: Double)? {
        gatherings.compactMap { place in place.point.map { (place: place, distance: metres(here, $0)) } }
            .filter { $0.distance <= gatheringRadius }
            .min { $0.distance < $1.distance }
    }

    /// Events and spaces as meeting places (web ContactForm `gatherings`).
    public static func gatheringPlaces(events: [EventItem], spaces: [SpaceItem], fixtures: DemoFixtures? = nil) -> [MeetingPlace] {
        let records: [any GatheringRecord] = events.map { $0 as any GatheringRecord } + spaces.map { $0 as any GatheringRecord }
        return records.map { item in
            let point = Gatherings.point(item, fixtures: fixtures)
            return MeetingPlace(name: item.title, address: item.address, latitude: point.latitude, longitude: point.longitude,
                                source: "nearby")
        }
    }
}
