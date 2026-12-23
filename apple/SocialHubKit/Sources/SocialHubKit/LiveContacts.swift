// Contacts in live mode live only in the core's encrypted journal (and, for accounts, the
// end-to-end encrypted sync), never in the app's plain JSON files (data-inventory F4, owner
// decision 28 Nov 2026): the same `contacts`, `contact_save`, `contact_delete` and `photo` ops
// as the web worker. Photo ids are `core:<contact>:<object>` and resolve through the core.
//
// Web counterparts: frontend/src/lib/backend/contact-map.ts, real.ts (contacts)
import Foundation

public enum LiveContactMap {
    static func clean(_ object: [String: JSONValue]) -> JSONValue {
        .object(object.filter { !$0.value.isNull && $0.value != .string("") })
    }
    static func point(_ latitude: Double?, _ longitude: Double?) -> [String: JSONValue] {
        guard let latitude, let longitude else { return [:] }
        return ["latitude": .number(latitude), "longitude": .number(longitude)]
    }
    static func text(_ value: String?) -> JSONValue { value.map(JSONValue.string) ?? .null }

    /// `core:<contact>:<object>` for a contact with a core photo (web `corePhotoId`).
    public static func photoId(_ contact: JSONValue) -> String? {
        guard let id = contact["id"].string, let object = contact["photo"]["object_id"].string else { return nil }
        return "core:\(id):\(object)" // i18n-ignore: identifier
    }
    public static func isCorePhoto(_ id: String?) -> Bool {
        id?.hasPrefix("core:") == true || id?.hasPrefix("core-background:") == true
    }

    private static func backgroundId(_ contact: JSONValue) -> String? {
        guard let id = contact["id"].string, let object = contact["background"].string else { return nil }
        return "core-background:\(id):\(object)" // i18n-ignore: identifier
    }

    /// Draft → whole-contact form (web `toCoreForm`); account ids only for accounts the core knows.
    public static func coreForm(_ draft: ContactDraft, existing: SavedContact?) -> JSONValue {
        let known = Set((existing?.accounts ?? []).map(\.id))
        let cities = draft.homeCities.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var met: JSONValue = .null
        if let m = draft.meetingPlace {
            met = clean(["name": .string(m.name), "date": text(m.date), "address": text(m.address), "city": text(m.city), "country": text(m.country),
                         "source": .string(m.source), "space_id": text(m.spaceId), "event_id": text(m.eventId)]
                .merging(point(m.latitude, m.longitude)) { $1 })
        }
        let home: JSONValue = draft.homeAddress.map(place) ?? .null
        let accounts: [JSONValue] = draft.accounts.map { a in
            let platform = ContactLinks.socialProfilePlatform(a.kind) == nil ? a.platform : .link
            return clean(["id": known.contains(a.id) ? .string(a.id) : .null, "platform": .string(platform.rawValue), "kind": .string(a.kind),
                   "raw": .string(a.raw), "href": text(a.href), "label": .string(a.label), "handle": text(a.handle),
                   "phone": text(a.phone), "note": text(a.note), "via": .string(a.via)])
        }
        var form: [String: JSONValue] = [
            "name": .string(draft.name.trimmingCharacters(in: .whitespaces)),
            "phone": .string(draft.phone.trimmingCharacters(in: .whitespaces)),
            "home_cities": .array(cities.map { name in
                let p = draft.homeCityPoints[name]
                return clean(["name": .string(name)].merging(point(p?.latitude, p?.longitude)) { $1 })
            }),
            "home_address": home,
            "met": met,
            "accounts": .array(accounts),
        ]
        if let order = draft.messengerOrder { form["messenger_order"] = .array(order.map { .string($0) }) }
        if let email = draft.email { form["email"] = .string(email.trimmingCharacters(in: .whitespaces)) }
        if let notes = draft.notes { form["notes"] = .string(notes.trimmingCharacters(in: .whitespaces)) }
        form["birthday"] = draft.birthday?.json ?? .null
        if let existing, let close = existing.closeFriend, existing.notMet != true {
            form["relationship"] = .string(close ? "close_friend" : "met")
        }
        return .object(form)
    }

    /// A home address as a core place (web `placeFromHome`).
    public static func place(_ h: HomeAddress) -> JSONValue {
        clean(["label": .string(h.label), "street": text(h.street), "housenumber": text(h.housenumber),
               "postcode": text(h.postcode), "city": text(h.city), "country": text(h.country), "source": .string(h.source)]
            .merging(point(h.latitude, h.longitude)) { $1 })
    }
    /// A core place (display form) as a home address (web `homeFromPlace`); null: none.
    public static func homeAddress(_ h: JSONValue) -> HomeAddress? {
        guard h.object != nil else { return nil }
        return HomeAddress(label: h["label"].string ?? "", street: h["street"].string, housenumber: h["housenumber"].string,
                           postcode: h["postcode"].string, city: h["city"].string, country: h["country"].string,
                           latitude: h["latitude"].double, longitude: h["longitude"].double, source: h["source"].text ?? "typed")
    }

    public static func meetingPlace(_ m: JSONValue) -> MeetingPlace? {
        guard let name = m["name"].text else { return nil }
        return MeetingPlace(name: name, address: m["address"].string, city: m["city"].string,
                            country: m["country"].string, latitude: m["latitude"].double,
                            longitude: m["longitude"].double, source: m["source"].text ?? "typed", date: m["date"].string,
                            spaceId: m["space_id"].text, eventId: m["event_id"].text)
    }

    /// Core contact view → the app's saved contact (web `toSavedContact`).
    public static func savedContact(_ c: JSONValue) -> SavedContact? {
        guard let id = c["id"].string else { return nil }
        var points: [String: GeoPoint] = [:]
        for city in c["home_cities"].array ?? [] {
            if let name = city["name"].text, let lat = city["latitude"].double, let lon = city["longitude"].double {
                points[name] = GeoPoint(latitude: lat, longitude: lon)
            }
        }
        let created = c["created_at"].string ?? ""
        let accounts: [LinkedAccount] = (c["accounts"].array ?? []).compactMap { a in
            guard let raw = a["raw"].string, let storedPlatform = a["platform"].string.flatMap(ContactPlatform.init(rawValue:)) else { return nil }
            let kind = a["kind"].string ?? ""
            let platform = storedPlatform == .link ? ContactLinks.socialProfilePlatform(kind) ?? .link : storedPlatform
            return LinkedAccount(id: a["id"].string ?? "\(storedPlatform.rawValue):\(raw)", platform: platform, kind: kind, // i18n-ignore: identifier
                                 raw: raw, href: a["href"].string, label: a["label"].string ?? raw, handle: a["handle"].string,
                                 phone: a["phone"].string, note: a["note"].string, addedAt: a["added_at"].string ?? created,
                                 via: a["via"].text ?? "typed")
        }
        let met = meetingPlace(c["met"])
        let home = homeAddress(c["home_address"])
        var saved = SavedContact(id: id, name: c["name"].string ?? "", email: c["email"].string ?? "", phone: c["phone"].string ?? "",
                            notes: c["notes"].string ?? "", accounts: accounts, addedAt: c["created_at"].string,
                            updatedAt: c["updated_at"].string, photoId: photoId(c),
                            homeCities: (c["home_cities"].array ?? []).compactMap { $0["name"].text }, meetingPlace: met,
                            homeAddress: home, homeCityPoints: points.isEmpty ? nil : points,
                            closeFriend: c["relationship"].string == "close_friend", backgroundId: backgroundId(c),
                            birthday: BirthdayDay(c["birthday"]))
        let order = (c["messenger_order"].array ?? []).compactMap { $0.string }
        saved.messengerOrder = order.isEmpty ? nil : order
        saved.notMet = c["relationship"].string == "contact"
        saved.imported = c["imported"].bool
        return saved
    }
}

extension LiveSession {
    /// The contact book from the encrypted journal, newest first.
    public func loadContacts() async throws -> [SavedContact] {
        let list = try await call("contacts").array ?? []
        return list.compactMap(LiveContactMap.savedContact).sorted { ($0.addedAt ?? "") > ($1.addedAt ?? "") }
    }
    /// Saves into the encrypted journal (new: `id` nil). `photo` is new JPEG bytes; `removePhoto`
    /// drops the stored one.
    public func saveContact(_ draft: ContactDraft, id: String?, existing: SavedContact?, photo: Data?,
                            removePhoto: Bool) async throws -> SavedContact {
        var args: JSONValue = ["form": LiveContactMap.coreForm(draft, existing: existing), "remove_photo": .bool(removePhoto)]
        if let id { args["id"] = .string(id) }
        let saved = try await call("contact_save", args, bytes: photo)
        guard let contact = LiveContactMap.savedContact(saved) else { throw CoreError("invalid_contact") }
        return contact
    }
    public func importLocalContact(_ draft: ContactDraft, existing: SavedContact?, photo: Data?) async throws -> SavedContact {
        var args: JSONValue = ["form": LiveContactMap.coreForm(draft, existing: existing)]
        if let existing { args["id"] = .string(existing.id) }
        let saved = try await call("contact_import", args, bytes: photo)
        guard let contact = LiveContactMap.savedContact(saved) else { throw CoreError("invalid_contact") }
        return contact
    }

    public func deleteContact(_ id: String) async throws {
        try await call("contact_delete", ["id": .string(id)])
    }
    /// A contact's decrypted photo (`core:<contact>:<object>` ids).
    public func contactPhoto(_ photoId: String) async throws -> Data {
        let parts = photoId.split(separator: ":")
        guard parts.count == 3 else { throw CoreError("invalid_photo_id") }
        return try await client.contactPhoto(id: (parts[0] == "core-background" ? "background:" : "") + parts[1])
    }

    public func saveContactBackground(_ id: String, photo: Data?) async throws -> SavedContact {
        let saved = try await call("contact_background_set", ["id": .string(id)], bytes: photo)
        guard let contact = LiveContactMap.savedContact(saved) else { throw CoreError("invalid_contact") }
        return contact
    }
}

public struct ScannedConnection: Sendable {
    let code: ConnectionQR.Code
    let ticket: String
    let peer: JSONValue
    let hasSharedProfile: Bool
    public let personId: String
    public let prefill: PrivateProfile.Prefill
}

extension LiveSession {
    public func previewConnection(_ code: ConnectionQR.Code) async throws -> ScannedConnection {
        await start()
        let result = try await call("connection_preview", ["token": .string(code.token), "key": code.key.map(JSONValue.string) ?? .null])
        let peer = result["peer"]
        guard let id = peer["id"].text, let ticket = result["ticket"].text else { throw CoreError("invalid_connection_code") }
        let person = personId(id)
        guard person != "me" else { throw CoreError("own_connection_code") }
        var namedCode = code
        if namedCode.username.isEmpty { namedCode.username = peer["username"].text ?? "" }
        let shared = result["shared"]
        let prefill = PrivateProfile.prefill(code: namedCode, personId: person, shared: shared.isNull ? nil : shared)
        return ScannedConnection(code: code, ticket: ticket, peer: peer, hasSharedProfile: !shared.isNull,
                                 personId: person, prefill: prefill)
    }

    public func saveScannedContact(_ scan: ScannedConnection) async throws -> SavedContact {
        if phase == .signedOut { _ = try await call("guest_start") }
        if let existing = PrivateMessengers.record(for: scan.personId, in: try await loadContacts()) {
            guard scan.hasSharedProfile else { return existing }
            let accounts = LiveContactMap.coreForm(scan.prefill.draft, existing: nil)["accounts"]
            let saved = try await call("contact_refresh_shared", ["id": .string(existing.id), "accounts": accounts])
            guard let contact = LiveContactMap.savedContact(saved) else { throw CoreError("invalid_contact") }
            return contact
        }
        return try await saveContact(scan.prefill.draft, id: nil, existing: nil, photo: scan.prefill.photo, removePhoto: false)
    }

    /// Makes the connection and returns as soon as their profile can open (Marco, 23 Dec: speed
    /// after a scan). With the code's one-time key (`&o=`, decision B) the redemption also returns
    /// their sealed profile, opened by the core, so About me shows at once; the card to them goes
    /// in `finishScannedConnection`, after the profile opened.
    public func redeemConnection(_ scan: ScannedConnection) async throws {
        try await connectDevice(.connect)
        let result = try await call("connection_redeem", [
            "ticket": .string(scan.ticket), "token": .string(scan.code.token), "peer": scan.peer,
            "once": scan.code.once.map(JSONValue.string) ?? .null, "card": false,
        ])
        let id = remember(scan.peer)
        guard let coreId = scan.peer["id"].text else { return }
        if let index = people.firstIndex(where: { $0.id == id }) {
            // The server accepted the scan: connected now; the connections list confirms it later.
            people[index].connected = true
            if let name = result["private_profile"]["shared"]["name"].text { people[index].name = displayName(coreId, fallback: name) }
        }
        let shared = result["private_profile"]["shared"]
        if shared.object != nil { applyPeerPrivateProfile(coreId, shared: shared) }
        onChange?()
        // Their private picture and background open with the manifests the core just stored.
        refreshPeerImagesLater()
        refreshPeerBackgroundsLater()
    }

    /// After the scanned profile opened, in the background: this device's card to them (its
    /// profile key and names), then the connections list.
    public func finishScannedConnection(_ scan: ScannedConnection) async {
        if let coreId = scan.peer["id"].text {
            _ = try? await call("connection_card_publish", ["peer_id": .string(coreId)])
        }
        try? await refreshConnections()
    }

    /// When the scanner camera opens: a guest who already has a name and consent registers its
    /// device now, while the camera looks for a code, so nothing waits on it after the scan.
    /// Never asks for anything (the name sheet still comes after a scan when needed).
    public func prepareForScan() async {
        await start()
        guard phase != .signedIn, hasProfile else { return }
        try? await connectDevice(.connect)
    }

    public func shareMeetingPlace(with peer: String, place: MeetingPlace, on contact: SavedContact) async throws {
        var draft = ContactDraft(contact: contact)
        draft.meetingPlace = place
        _ = try await saveContact(draft, id: contact.id, existing: contact, photo: nil, removePhoto: false)
        try await call("meeting_place_share", ["peer_id": .string(String(peer.dropFirst(5))),
                                               "place": LiveContactMap.coreForm(draft, existing: contact)["met"]])
    }
}
