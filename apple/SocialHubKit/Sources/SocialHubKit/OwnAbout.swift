// Your own About me, edited in place on your profile (owner request, 5 Dec 2026), and what other
// people's About me shows.
//
// Two variants of each own field:
// - **For people you've met**: the end-to-end encrypted private profile (`note`, `home_city`,
//   `accounts`/`phone`/`email`, the private name). Connections and people who scan your QR open
//   it on their device (docs/specs/private-profile.md).
// - **Public** (accounts only): the public profile (`about`, `city`, `links`, the public display
//   name). Everyone sees it; the text is checked against the community guidelines before it is
//   saved. `public_profile_set` changes only the keys it is given.
//
// Saves are queued, so two fields saved at once never overwrite each other (each save reads the
// current profile first). The fixtures demo keeps the same shape on this device
// (`DemoOwnProfile`, web `socialhub.demoOwnProfile`).
//
// Web counterparts: frontend/src/lib/own-profile.ts, frontend/src/lib/components/OwnAbout.tsx,
// AboutField.tsx, OwnSharedProfile.tsx (store), PublicLinks.tsx (safeHref),
// frontend/src/lib/backend/types.ts (PublicLink, PublicProfileFields),
// frontend/src/lib/public-directory.ts (loadPublicDetails), frontend/src/lib/pages/ProfilePage.tsx
// (aboutText, aboutCity)
import Foundation

/// A messenger link the owner marked public (shown to everyone on the public profile).
public struct PublicLink: Codable, Hashable, Sendable {
    public enum Platform: String, Codable, Hashable, Sendable, CaseIterable {
        case signal, telegram, whatsapp, instagram, phone, email, link

        public var label: String {
            switch self {
            case .signal: "Signal"
            case .telegram: "Telegram"
            case .whatsapp: "WhatsApp"
            case .instagram: "Instagram"
            case .phone: "Phone"
            case .email: "Email"
            case .link: "Link"
            }
        }
    }

    public var platform: Platform
    public var raw: String
    public var href: String?
    public var label: String?

    public init(platform: Platform, raw: String, href: String? = nil, label: String? = nil) {
        self.platform = platform; self.raw = raw; self.href = href; self.label = label
    }

    /// One link from the server (`{platform, raw, href?, label?}`); nil for an unknown shape.
    public init?(json: JSONValue) {
        guard let platform = json["platform"].string.flatMap(Platform.init(rawValue:)),
              let raw = json["raw"].text else { return nil }
        self.init(platform: platform, raw: raw, href: json["href"].text, label: json["label"].text)
    }

    /// A list from the server, skipping entries this app doesn't know.
    public static func list(_ json: JSONValue) -> [PublicLink] {
        (json.array ?? []).compactMap(PublicLink.init(json:))
    }

    /// The core's shape (the server refuses unknown keys).
    public var json: JSONValue {
        var object: [String: JSONValue] = ["platform": .string(platform.rawValue), "raw": .string(raw)]
        if let href { object["href"] = .string(href) }
        if let label { object["label"] = .string(label) }
        return .object(object)
    }

    /// Only links with a safe scheme open; anything else shows as a plain circle (web `safeHref`).
    public static func safe(_ href: String?) -> String? {
        guard let href = href?.trimmingCharacters(in: .whitespacesAndNewlines), !href.isEmpty else { return nil }
        let lower = href.lowercased()
        return ["https:", "http:", "tel:", "mailto:", "sms:", "sgnl:"].contains(where: lower.hasPrefix) ? href : nil
    }

    public var safeHref: String? { Self.safe(href) }

    /// "Instagram @ari.bikes" (the circle's accessibility name).
    public var name: String { L10n.Profile.linkName(field: platform.label, value: label ?? raw) }

    public init(from decoder: Decoder) throws {
        let json = try JSONValue(from: decoder)
        guard let link = PublicLink(json: json) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "public link"))
        }
        self = link
    }

    public func encode(to encoder: Encoder) throws { try json.encode(to: encoder) }
}

/// A change to the public profile: only the keys set here are sent, so the others keep their
/// value (`PUT /me/public-profile`, web `updatePublic(change)`). Empty text clears a field.
public struct PublicProfileChange: Equatable, Sendable {
    public private(set) var args: [String: JSONValue] = [:]

    public init() {}

    private static func text(_ value: String?) -> JSONValue {
        let clean = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? .null : .string(clean)
    }

    public static func name(_ value: String?) -> PublicProfileChange {
        var change = PublicProfileChange()
        change.args["name"] = text(value)
        return change
    }

    public static func about(_ value: String?) -> PublicProfileChange {
        var change = PublicProfileChange()
        change.args["about"] = text(value)
        return change
    }

    /// The public city and its centre (nil: none or not found); no city clears both.
    public static func city(_ value: String?, point: GeoPoint?) -> PublicProfileChange {
        var change = PublicProfileChange()
        let city = text(value)
        change.args["city"] = city
        change.args["city_point"] = city.isNull ? .null : point.map { .array([.number($0.latitude), .number($0.longitude)]) } ?? .null
        return change
    }

    /// The About me story's public items, in order (AboutStory.swift; checked by the server).
    public static func story(_ items: [JSONValue]) -> PublicProfileChange {
        var change = PublicProfileChange()
        change.args["story"] = .array(items)
        return change
    }

    public static func links(_ links: [PublicLink]) -> PublicProfileChange {
        var change = PublicProfileChange()
        change.args["links"] = .array(links.map(\.json))
        return change
    }

    /// The stored public fields after this change (the fixtures demo; the server does the same).
    public func applied(to fields: JSONValue) -> JSONValue {
        var object = fields.object ?? [:]
        for (key, value) in args { object[key] = value }
        return .object(object)
    }
}

/// The fixtures demo's own profile on this device (web `socialhub.demoOwnProfile`): the private
/// profile's shape and the public profile's.
public struct DemoOwnProfile: Codable, Equatable, Sendable {
    public var shared: JSONValue
    public var publicFields: JSONValue

    public init(shared: JSONValue, publicFields: JSONValue) {
        self.shared = shared
        self.publicFields = publicFields
    }

    /// The first start (web `demoLoad`): from the demo person.
    public init(me: Person) {
        var shared: [String: JSONValue] = ["name": .string(me.privateName ?? me.name)]
        shared["note"] = me.about.isEmpty ? .null : .string(me.about)
        shared["home_city"] = me.homeCity.map { ["name": .string($0)] } ?? .null
        self.shared = .object(shared)
        publicFields = ["name": .null, "city": me.homeCity.map(JSONValue.string) ?? .null, "city_point": .null,
                        "about": .null, "links": []]
    }

    /// What the own profile page shows after a save (web `demoSave`).
    public func apply(to me: inout Person) {
        me.about = shared["note"].string ?? ""
        if let name = shared["name"].text { me.name = name; me.privateName = name }
        if let city = shared["home_city"]["name"].text { me.homeCity = city }
        me.privateAbout = OwnAbout.note(shared).nilIfEmpty
        me.privateHomeCity = OwnAbout.homeCity(shared).nilIfEmpty
        let fields = OwnPublicProfile(publicFields)
        me.publicAbout = fields.about
        me.publicLinks = fields.links
        // The About me story (AboutStory.swift).
        me.publicStory = fields.story
        me.privateStory = StoryItem.list(shared["story"], visibility: .met)
    }
}

public enum OwnAbout {
    /// Lengths: the private text fits the private profile easily; the public one is shorter.
    public static let privateAboutMax = 1000
    public static let publicAboutMax = 500
    public static let cityMax = 80
    public static let privateNameMax = 80
    public static let publicNameMax = 40

    // MARK: Wording (web OwnAbout.tsx, OwnSharedProfile.tsx)

    public static var met: String { L10n.Story.audienceMet }
    public static var everyone: String { L10n.Story.audienceEveryone }
    public static var aboutHeading: String { L10n.Story.aboutHeading }
    public static var aboutPrivatePlaceholder: String { L10n.Story.aboutPrivatePlaceholder }
    public static var aboutPublicPlaceholder: String { L10n.Story.aboutPublicPlaceholder }
    public static var cityHeading: String { L10n.Story.cityHeading }
    public static var cityPrivatePlaceholder: String { L10n.Story.cityPrivatePlaceholder }
    public static var cityPublicPlaceholder: String { L10n.Story.cityPublicPlaceholderShort }
    public static var nameHeading: String { L10n.Story.nameHeading }
    public static var namePrivatePlaceholder: String { L10n.Story.namePrivatePlaceholder }
    public static var namePublicPlaceholder: String { L10n.Story.namePublicPlaceholder }
    public static func usernameLine(_ username: String) -> String { L10n.Story.usernameLine(username: username) }
    public static var messengersHeading: String { L10n.Profile.messengersHeading }
    public static func messengerSaved(public: Bool) -> String {
        `public` ? L10n.Profile.messengerSavedPublic : L10n.Profile.messengerSavedPrivate
    }
    public static var saved: String { L10n.Story.saved }
    public static var saveFailed: String { L10n.Story.saveFailed }
    /// Settings → Account and profile (web AppShell `data-settings-username`).
    public static func settingsUsername(_ handle: String) -> String {
        handle.hasPrefix("@") ? handle : "@\(handle)"
    }
    public static var settingsUsernameNote: String { " " + L10n.Profile.settingsUsernameNote }

    // MARK: Private profile fields

    /// Your "about me" for people you've met (`shared.note`).
    public static func note(_ shared: JSONValue) -> String {
        shared["note"].string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Your home city for people you've met (`shared.home_city.name`).
    public static func homeCity(_ shared: JSONValue) -> String {
        shared["home_city"]["name"].string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// The private profile with a new note (empty clears it); everything else kept.
    public static func withNote(_ shared: JSONValue, _ text: String) -> JSONValue {
        var object = shared.object ?? [:]
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        object["note"] = clean.isEmpty ? .null : .string(clean)
        return .object(object)
    }

    /// The private profile with a new private name (empty clears it; the fixtures demo).
    public static func withPrivateName(_ shared: JSONValue, _ name: String) -> JSONValue {
        var object = shared.object ?? [:]
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        object["name"] = clean.isEmpty ? .null : .string(clean)
        return .object(object)
    }

    /// The private profile with a new home city `{name, lat_e6, lon_e6}` (empty clears it).
    public static func withHomeCity(_ shared: JSONValue, _ name: String, point: GeoPoint?) -> JSONValue {
        var object = shared.object ?? [:]
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            object["home_city"] = .null
        } else {
            var place: [String: JSONValue] = ["name": .string(clean)]
            if let point {
                place["lat_e6"] = .number((point.latitude * 1e6).rounded())
                place["lon_e6"] = .number((point.longitude * 1e6).rounded())
            }
            object["home_city"] = .object(place)
        }
        return .object(object)
    }

    /// What a field saves: trailing spaces of each line dropped, then trimmed (web AboutField `save`).
    public static func cleaned(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                var line = Substring(line)
                while let last = line.last, last == " " || last == "\t" { line = line.dropLast() }
                return String(line)
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A field's error line: the friendly sentence of a server code, a message thrown by the app
    /// (`OwnAbout.Problem`), else "Couldn’t save. Try again." (web AboutField `save`).
    public static func errorText(_ error: Error) -> String {
        if let problem = error as? Problem { return problem.message }
        let friendly = CoreErrors.message(error, fallback: "")
        return friendly.isEmpty ? saveFailed : friendly
    }

    /// A user-facing reason a field can't be saved (a check in the app).
    public struct Problem: Error, Equatable, Sendable {
        public let message: String
        public init(_ message: String) { self.message = message }
    }

    // MARK: Ways to reach you, public or not

    /// The public shape of one of your ways to reach you (web `publicLinkOf`).
    public static func publicLink(_ entry: PrivateMessengers.Entry) -> PublicLink {
        let platform: PublicLink.Platform = switch entry.field {
        case .signal: .signal
        case .telegram: .telegram
        case .whatsapp: .whatsapp
        case .instagram: .instagram
        case .phone: .phone
        case .email: .email
        default: .link
        }
        return PublicLink(platform: platform, raw: entry.value, href: entry.href, label: entry.value)
    }

    /// Is this entry also on the public profile? Matched by link, else by the typed value.
    public static func isPublic(_ entry: PrivateMessengers.Entry, links: [PublicLink]) -> Bool {
        links.contains { link in (entry.href != nil && link.href == entry.href) || link.raw == entry.value }
    }

    /// The public links after the private list was saved (web OwnSharedProfile `store`): the
    /// entry the form saved (new to the list, or the one it replaced) is public when `publish` is
    /// on; every other entry keeps whether it was public. Removed entries drop out.
    public static func publicLinks(before: [PrivateMessengers.Entry], after: [PrivateMessengers.Entry],
                                   replacing: String?, publish: Bool?, current: [PublicLink]) -> [PublicLink] {
        func key(_ entry: PrivateMessengers.Entry) -> String { entry.href ?? entry.value }
        let earlier = Set(before.map(key))
        let replaced = before.first { $0.id == replacing }
        func touched(_ entry: PrivateMessengers.Entry) -> Bool {
            publish != nil && (!earlier.contains(key(entry)) || (replaced.map(key) == key(entry)))
        }
        return after.filter { touched($0) ? publish == true : isPublic($0, links: current) }.map(publicLink)
    }

    // MARK: Other people's About me (web ProfilePage `aboutText` / `aboutCity`)

    /// The text: people you've met see their private one (else their public one, else the demo
    /// bio); everyone else the public one (the demo's sample people their bio).
    public static func text(_ person: Person, connected: Bool) -> String {
        let candidates = connected ? [person.privateAbout, person.publicAbout, person.about]
                                   : [person.publicAbout, person.publicDirectory == true ? nil : person.about]
        return candidates.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
    }

    /// The city of the "From …" line ("" for none).
    public static func city(_ person: Person, connected: Bool) -> String {
        let candidates = connected ? [person.privateHomeCity, person.homeCity, person.location] : [person.homeCity, person.location]
        return candidates.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
    }

    /// "From Hamburg, Germany" (no handle any more); nil without a city.
    public static func fromLine(city: String, country: String?) -> String? {
        guard !city.isEmpty else { return nil }
        if let country, !country.isEmpty, !city.contains(",") { return L10n.Story.fromCityCountry(city: city, country: country) }
        return L10n.Story.fromCity(city: city)
    }

    /// The empty text: "Nothing here yet." on your own, "<First> hasn’t written anything yet."
    public static func empty(firstName: String, own: Bool) -> String {
        own ? L10n.Story.emptyOwn : L10n.Story.emptyOther(name: firstName)
    }
}

/// Which version of your own About me is shown and edited (owner request, 5 Dec 2026): one
/// switch at the top, "People you’ve met" (the end-to-end encrypted private profile) or
/// "Everyone" (the public profile). Accounts only; guests always see the private version
/// (web OwnAbout `audience`).
public enum OwnAboutAudience: String, CaseIterable, Hashable, Sendable {
    case met
    case everyone = "public"

    public var label: String { self == .met ? OwnAbout.met : OwnAbout.everyone }
    /// "about-audience-met" / "about-audience-public".
    public var identifier: String { "about-audience-\(rawValue)" }
    /// The audience of a story card added on this tab.
    public var storyVisibility: StoryVisibility { self == .met ? .met : .everyone }
}

extension OwnAbout {
    // MARK: The audience switch (web OwnAbout.tsx)

    public static var audienceMetNote: String { L10n.Story.audienceNoteMet }
    public static var audiencePublicNote: String { L10n.Story.audienceNotePublic }
    public static var audienceGuestNote: String { L10n.Story.audienceNoteGuest }

    /// The tab in effect: guests have no switch, so always "People you’ve met".
    public static func audience(_ selected: OwnAboutAudience, account: Bool) -> OwnAboutAudience {
        account ? selected : .met
    }

    /// The one muted line under the switch (or alone, for guests).
    public static func audienceNote(_ audience: OwnAboutAudience, account: Bool) -> String {
        guard account else { return audienceGuestNote }
        return audience == .met ? audienceMetNote : audiencePublicNote
    }

    // MARK: Ways to reach me per audience (web OwnSharedProfile.tsx)

    /// The hint under the circles when the tab shows none ("" when there are some: the
    /// explanation is the note at the top).
    public static func messengersHint(_ audience: OwnAboutAudience, empty: Bool) -> String {
        guard empty else { return "" }
        return audience == .met ? L10n.Profile.messengersEmptyMet : L10n.Profile.messengersEmptyPublic
    }

    /// The add form's heading for private entries that can be made public (Everyone tab).
    public static var showExistingHeading: String { L10n.Profile.showExisting }

    /// A chip that makes an existing private entry public.
    public static func showExistingLabel(_ entry: PrivateMessengers.Entry) -> String {
        L10n.Profile.a11yShowExisting(field: entry.field.label, value: entry.value)
    }

    /// The × on the Everyone tab: it only takes the entry off the public profile.
    public static func hideFromEveryone(_ entry: PrivateMessengers.Entry) -> String {
        L10n.Profile.a11yHideMessenger(field: entry.field.label, value: entry.value)
    }

    /// The circles a tab shows: all your entries for people you've met, only the public ones
    /// for everyone.
    public static func entries(_ entries: [PrivateMessengers.Entry], links: [PublicLink],
                               audience: OwnAboutAudience) -> [PrivateMessengers.Entry] {
        audience == .met ? entries : entries.filter { isPublic($0, links: links) }
    }

    /// Private entries not public yet: the Everyone tab's "Or show one you already have" chips.
    public static func publishable(_ entries: [PrivateMessengers.Entry], links: [PublicLink]) -> [PrivateMessengers.Entry] {
        entries.filter { !isPublic($0, links: links) }
    }

    /// The public links with this entry added (unchanged when it is already public).
    public static func linksShowing(_ entry: PrivateMessengers.Entry, current: [PublicLink]) -> [PublicLink] {
        isPublic(entry, links: current) ? current : current + [publicLink(entry)]
    }

    /// The public links without this entry (it stays in the private profile).
    public static func linksHiding(_ entry: PrivateMessengers.Entry, current: [PublicLink]) -> [PublicLink] {
        current.filter { !isPublic(entry, links: [$0]) }
    }

    /// Whether a saved entry is public afterwards: always on the Everyone tab; on the met tab a
    /// new entry stays private and a changed one keeps whether it was public.
    public static func publishOnSave(_ audience: OwnAboutAudience, replacing: PrivateMessengers.Entry?,
                                     links: [PublicLink]) -> Bool {
        if audience == .everyone { return true }
        return replacing.map { isPublic($0, links: links) } ?? false
    }

    // MARK: Story per audience (web OwnStory.tsx)

    /// The cards a tab shows: the whole story (merged order) for people you've met, only the
    /// public cards for everyone.
    public static func story(_ items: [StoryItem], audience: OwnAboutAudience) -> [StoryItem] {
        audience == .met ? items : items.filter { $0.visibility == .everyone }
    }

    /// Moves a card within what the tab shows (`from`/`to` index the shown list) and returns the
    /// whole merged story. On the Everyone tab the public cards are reordered among the places
    /// they hold, so the private cards keep their relative placement.
    public static func moveStory(_ items: [StoryItem], audience: OwnAboutAudience, from: Int, to: Int) -> [StoryItem] {
        guard audience == .everyone else { return AboutStory.move(items, from: from, to: to) }
        let slots = items.indices.filter { items[$0].visibility == .everyone }
        let moved = AboutStory.move(slots.map { items[$0] }, from: from, to: to)
        var next = items
        for (slot, item) in zip(slots, moved) { next[slot] = item }
        return next
    }
}

/// The own profile's data source (web `OwnProfileApi`): the live session's private and public
/// profile, or the fixtures demo's local copy. Every change goes through one queue.
@MainActor
public struct OwnProfileStore {
    public var shared: @MainActor () async throws -> JSONValue
    public var setShared: @MainActor (JSONValue) async throws -> JSONValue
    public var setPrivateName: @MainActor (String) async throws -> Void
    /// Accounts only: guests have no public profile.
    public var publicFields: (@MainActor () async throws -> OwnPublicProfile)?
    public var setPublic: (@MainActor (PublicProfileChange) async throws -> OwnPublicProfile)?

    public init(shared: @escaping @MainActor () async throws -> JSONValue,
                setShared: @escaping @MainActor (JSONValue) async throws -> JSONValue,
                setPrivateName: @escaping @MainActor (String) async throws -> Void,
                publicFields: (@MainActor () async throws -> OwnPublicProfile)? = nil,
                setPublic: (@MainActor (PublicProfileChange) async throws -> OwnPublicProfile)? = nil) {
        self.shared = shared
        self.setShared = setShared
        self.setPrivateName = setPrivateName
        self.publicFields = publicFields
        self.setPublic = setPublic
    }

    /// Whether the public variants exist (a signed-up account, or the demo profile).
    public var account: Bool { setPublic != nil }

    /// The last queued save; the next one starts after it (web own-profile.ts `serial`).
    private static var tail: Task<Void, Never>?

    static func serial<T: Sendable>(_ work: @escaping @MainActor () async throws -> T) async throws -> T {
        let previous = tail
        let task = Task { @MainActor () async throws -> T in
            await previous?.value
            return try await work()
        }
        tail = Task { @MainActor in _ = await task.result }
        return try await task.value
    }

    /// Reads the current private profile, changes it and stores it, after any save still running.
    @discardableResult
    public func updateShared(_ change: @escaping @MainActor (JSONValue) throws -> JSONValue) async throws -> JSONValue {
        let read = shared
        let write = setShared
        return try await Self.serial {
            try await write(try change(try await read()))
        }
    }

    public func savePrivateName(_ name: String) async throws {
        let write = setPrivateName
        try await Self.serial { try await write(name) }
    }

    /// Changes only the given public fields (accounts).
    @discardableResult
    public func updatePublic(_ change: PublicProfileChange) async throws -> OwnPublicProfile {
        guard let write = setPublic else { throw CoreError.accountRequired }
        return try await Self.serial { try await write(change) }
    }
}

extension LiveSession {
    /// The own About me through the core: the private profile for everyone, the public profile
    /// for signed-in accounts.
    public var ownProfileStore: OwnProfileStore {
        var store = OwnProfileStore(
            shared: { [unowned self] () async throws -> JSONValue in try await self.sharedProfile() },
            setShared: { [unowned self] (shared: JSONValue) async throws -> JSONValue in try await self.setSharedProfile(shared) },
            setPrivateName: { [unowned self] (name: String) async throws in _ = try await self.setPrivateName(name) })
        if isSignedIn {
            store.publicFields = { [unowned self] () async throws -> OwnPublicProfile in try await self.publicProfile() }
            store.setPublic = { [unowned self] (change: PublicProfileChange) async throws -> OwnPublicProfile in
                try await self.setPublicProfile(change)
            }
        }
        return store
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// The text of one About me field while it is edited (web AboutField.tsx `draft` and `typed`).
/// The private profile loads and decrypts late, so the value can arrive after the field was
/// opened: an untouched field follows it, and leaving it saves nothing. What was typed or picked
/// always counts.
public struct AboutDraft: Equatable, Sendable {
    public private(set) var text = ""
    /// Something was typed or picked since editing began.
    public private(set) var typed = false

    public init() {}

    /// Editing begins with the saved value.
    public mutating func begin(_ value: String) {
        text = value
        typed = false
    }

    /// The field's text changed. A text field may report the same text again; that is no typing.
    public mutating func enter(_ next: String) {
        guard next != text else { return }
        text = next
        typed = true
    }

    /// A suggestion was picked: always the person's own choice.
    public mutating func pick(_ next: String) {
        text = next
        typed = true
    }

    /// The saved value changed while the field is open.
    public mutating func follow(_ value: String) {
        if !typed { text = value }
    }

    /// What leaving the field saves over `value`, or nil when there is nothing to save.
    public func change(from value: String) -> String? {
        let next = OwnAbout.cleaned(text)
        guard typed, next != value.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return next
    }
}
