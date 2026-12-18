// Saved contacts on this device: the editable draft of the add-contact form, saving and
// deleting, display names, and the person-shaped cards that put contacts into the People
// city grids (home-city matches first, then met-there, newest first in each).
//
// Web counterparts: frontend/src/lib/demo.ts (ContactDraft, emptyDraft, draftFromContact,
// contactDisplayName, saveContact, deleteContact), frontend/src/lib/contact-cards.ts,
// frontend/src/lib/places.ts (placeCity, addressCity, knownCity)
import Foundation

/// The add-contact form's state (web `ContactDraft`). The photo is stored separately by the app.
public struct ContactDraft: Hashable, Sendable {
    public var name: String = ""
    public var phone: String = ""
    /// nil keeps the saved email (web `ContactDraft.email?`); private messengers set it.
    public var email: String?
    public var notes: String?
    /// A birthday for this contact (private to you); nil removes it.
    public var birthday: BirthdayDay?
    public var importSource: String?
    public var homeCities: [String] = []
    public var meetingPlace: MeetingPlace?
    /// Optional street-level home address (sensitive: device only).
    public var homeAddress: HomeAddress?
    /// Centres of home cities picked from suggestions, keyed by "City, Country" (People map).
    public var homeCityPoints: [String: GeoPoint] = [:]
    public var accounts: [LinkedAccount] = []
    public var photoId: String?
    /// Platform keys in the owner's priority order (`PrivateMessengers.reachOrder`).
    public var messengerOrder: [String]?
    /// The user edited home cities themselves; stop automatic prefill.
    public var homeCitiesTouched = false

    public init() {}

    /// Web `draftFromContact`.
    public init(contact: SavedContact) {
        name = contact.name
        phone = contact.phone
        email = contact.email
        notes = contact.notes
        birthday = contact.birthday
        importSource = contact.importSource
        homeCities = contact.homeCities ?? []
        meetingPlace = contact.meetingPlace
        homeAddress = contact.homeAddress
        homeCityPoints = contact.homeCityPoints ?? [:]
        accounts = contact.accounts ?? []
        photoId = contact.photoId
        messengerOrder = contact.messengerOrder
    }

    /// The form can be saved with a name, a linked account or a phone number.
    public var canSave: Bool {
        !ContactLinks.trimmed(name).isEmpty || !accounts.isEmpty || !ContactLinks.trimmed(phone).isEmpty
    }

    /// Prefill a removable home city unless the user already edited cities (web `prefillCity`).
    public mutating func prefillCity(_ city: String?) {
        guard let city, !city.isEmpty, !homeCitiesTouched, homeCities.isEmpty else { return }
        homeCities = [city]
    }
}

public enum ContactBook {
    public static let cardPrefix = "contact:"

    public static func wasImported(_ contact: SavedContact) -> Bool {
        if let imported = contact.imported { return imported }
        return ["signal", "telegram", "addressBook", "screenshot"].contains(contact.importSource ?? "") ||
        (contact.notes.range(of: #"^Last contact on Signal: \d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil &&
            contact.accounts?.contains { $0.platform == .signal && $0.href == "https://signal.me/#p/\(contact.phone)" } == true)
    }

    public static func importedWithoutMeeting(_ contact: SavedContact) -> Bool {
        (contact.notMet == true || contact.importSource != nil) && contact.meetingPlace == nil
    }

    public static func isoNow(_ date: Date = Date()) -> String {
        SharedFormatters.isoMilliseconds(date)
    }

    /// Web `contactDisplayName`.
    public static func displayName(name: String, accounts: [LinkedAccount]?, phone: String) -> String {
        let first = accounts?.first { ($0.handle?.isEmpty == false) || ($0.phone?.isEmpty == false) }
        let trimmedName = ContactLinks.trimmed(name)
        if !trimmedName.isEmpty { return trimmedName }
        if let label = first?.label, !label.isEmpty { return label }
        let trimmedPhone = ContactLinks.trimmed(phone)
        return trimmedPhone.isEmpty ? L10n.People.unnamedContact : trimmedPhone
    }

    public static func displayName(_ contact: SavedContact) -> String {
        displayName(name: contact.name, accounts: contact.accounts, phone: contact.phone)
    }

    /// Up to two initials for the placeholder portrait (web `initials`).
    public static func initials(_ name: String) -> String {
        var clean = name
        if clean.hasPrefix("@") || clean.hasPrefix("+") { clean.removeFirst() }
        let parts = clean.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let text: String
        if parts.count > 1, let first = parts.first?.first, let last = parts.last?.first {
            text = String(first) + String(last)
        } else {
            text = String((parts.first ?? "?").prefix(2))
        }
        return text.uppercased()
    }

    /// Create (id nil) or update a contact; returns the saved contact (web `saveContact`).
    @discardableResult
    public static func save(_ draft: ContactDraft, id: String? = nil, in contacts: inout [SavedContact],
                            newId: String = UUID().uuidString.lowercased(), now: String = isoNow()) -> SavedContact {
        let homeCities = draft.homeCities.map { ContactLinks.trimmed($0) }.filter { !$0.isEmpty }
        let points = draft.homeCityPoints.filter { homeCities.contains($0.key) }
        if let id, let index = contacts.firstIndex(where: { $0.id == id }) {
            var existing = contacts[index]
            existing.name = ContactLinks.trimmed(draft.name)
            existing.phone = ContactLinks.trimmed(draft.phone)
            if let email = draft.email { existing.email = ContactLinks.trimmed(email) }
            if let notes = draft.notes { existing.notes = notes }
            existing.homeCities = homeCities
            existing.meetingPlace = draft.meetingPlace
            existing.homeAddress = draft.homeAddress
            existing.accounts = draft.accounts
            existing.photoId = draft.photoId
            existing.messengerOrder = draft.messengerOrder
            existing.updatedAt = now
            existing.homeCityPoints = points.isEmpty ? nil : points
            contacts[index] = existing
            return existing
        }
        var contact = SavedContact(id: newId, name: ContactLinks.trimmed(draft.name), email: ContactLinks.trimmed(draft.email ?? ""),
                                   phone: ContactLinks.trimmed(draft.phone), notes: draft.notes ?? "",
                                   accounts: draft.accounts, addedAt: now, updatedAt: now, photoId: draft.photoId,
                                   homeCities: homeCities, meetingPlace: draft.meetingPlace, homeAddress: draft.homeAddress,
                                   homeCityPoints: points.isEmpty ? nil : points)
        contact.importSource = draft.importSource
        contact.messengerOrder = draft.messengerOrder
        contacts.insert(contact, at: 0)
        return contact
    }

    /// Removes a contact; returns it (so the app can delete its photo).
    @discardableResult
    public static func delete(_ id: String, in contacts: inout [SavedContact]) -> SavedContact? {
        guard let index = contacts.firstIndex(where: { $0.id == id }) else { return nil }
        return contacts.remove(at: index)
    }

    // MARK: Places

    /// "City, Country" of a meeting place (web `placeCity`).
    public static func placeCity(_ place: MeetingPlace?) -> String? {
        guard let city = place?.city, !city.isEmpty else { return nil }
        if let country = place?.country, !country.isEmpty { return "\(city), \(country)" } // i18n-ignore: place line
        return city
    }

    /// "City, Country" of a home address (web `addressCity`).
    public static func addressCity(_ address: HomeAddress?) -> String? {
        guard let city = address?.city, !city.isEmpty else { return nil }
        if let country = address?.country, !country.isEmpty { return "\(city), \(country)" } // i18n-ignore: place line
        return city
    }

    /// Centre of a known city label ("Berlin, Germany" → Berlin) from the fixture table.
    public static func knownCity(_ label: String?, in known: [String: GeoPoint]) -> GeoPoint? {
        guard let label, let city = label.split(separator: ",").first else { return nil }
        let key = ContactLinks.trimmed(String(city)).lowercased()
        return known[key] ?? known.first { $0.key.lowercased() == key }?.value
    }

    // MARK: Cards (contact-cards.ts)

    static func normalize(_ value: String?) -> String {
        guard let value, let first = value.split(separator: ",", omittingEmptySubsequences: false).first else { return "" }
        return ContactLinks.trimmed(String(first)).lowercased()
    }

    /// Home cities and the city where you met, without countries.
    public static func cities(_ contact: SavedContact) -> (home: [String], met: String?) {
        let home = (contact.homeCities ?? []).map { normalizeLabel($0) }.filter { !$0.isEmpty }
        let met = contact.meetingPlace?.city.map(normalizeLabel)
        return (home, (met?.isEmpty ?? true) ? nil : met)
    }

    static func normalizeLabel(_ value: String) -> String {
        ContactLinks.trimmed(String(value.split(separator: ",", omittingEmptySubsequences: false).first ?? ""))
    }

    /// Contacts for one city: home-city matches first, then met there; newest first in each.
    public static func inCity(_ contacts: [SavedContact], city: String) -> [SavedContact] {
        let key = normalize(city)
        let newest: (SavedContact, SavedContact) -> Bool = { ($0.addedAt ?? "") > ($1.addedAt ?? "") }
        let home = contacts.filter { cities($0).home.contains { normalize($0) == key } }.sorted(by: newest)
        let homeIds = Set(home.map(\.id))
        let met = contacts.filter { !homeIds.contains($0.id) && normalize(cities($0).met) == key }.sorted(by: newest)
        return home + met
    }

    /// Contacts without any city ("Around the world" grid), newest first.
    public static func withoutCity(_ contacts: [SavedContact]) -> [SavedContact] {
        contacts.filter { cities($0).home.isEmpty && cities($0).met == nil }
            .sorted { ($0.addedAt ?? "") > ($1.addedAt ?? "") }
    }

    // MARK: Photos

    /// Scheme of the `avatar`/`cover` path of a contact with a stored photo
    /// ("contact-photo:<photoId>"). The app resolves it from its on-device photo store; every
    /// view that draws a person's photo by path (cards, map pins, chats) shows it that way.
    public static let photoScheme = "contact-photo:"

    /// The avatar path of a stored contact photo, or "" without one (initials placeholder).
    public static func photoPath(_ photoId: String?) -> String {
        guard let photoId, !photoId.isEmpty else { return "" }
        return photoScheme + photoId
    }

    /// The photo id behind a "contact-photo:<id>" path, else nil.
    public static func photoId(fromPath path: String?) -> String? {
        guard let path, path.hasPrefix(photoScheme) else { return nil }
        let id = String(path.dropFirst(photoScheme.count))
        return id.isEmpty ? nil : id
    }

    /// Person-shaped card data so contacts reuse the profile cards. The id is "contact:<id>";
    /// `avatar`/`cover` hold the stored photo's path (`photoPath`), or "" for the initials
    /// placeholder (web `contactPerson`: `photoUrl(photoId) ?? placeholder`).
    public static func person(_ contact: SavedContact) -> Person {
        let name = displayName(contact)
        let city = contact.homeCities?.first.map(normalizeLabel)
        // Where you know them from: a home city, else the city you met in.
        let known = city ?? contact.meetingPlace?.city.map(normalizeLabel).flatMap { $0.isEmpty ? nil : $0 }
        let handle = contact.accounts?.first { $0.handle?.isEmpty == false }?.handle ?? ""
        let metAt = contact.meetingPlace?.name ?? ""
        return Person(id: cardPrefix + contact.id, name: name, handle: handle,
                      location: city ?? contact.meetingPlace?.city ?? "",
                      tagline: metAt.isEmpty ? "" : L10n.People.metAt(place: metAt), about: "",
                      avatar: photoPath(contact.photoId), cover: photoPath(contact.backgroundId),
                      connected: !importedWithoutMeeting(contact), following: false, mutual: 0, interests: [],
                      currentCity: known, homeCity: city, closeFriend: contact.closeFriend == true)
    }

    /// The saved contact behind a "contact:<id>" card id.
    public static func contactId(fromCard id: String) -> String? {
        id.hasPrefix(cardPrefix) ? String(id.dropFirst(cardPrefix.count)) : nil
    }
}
