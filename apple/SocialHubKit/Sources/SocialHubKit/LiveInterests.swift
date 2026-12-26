// Interests on the live core (docs/specs/interests.md). Custom tags are checked before they are
// added or made public (`interest_check {tag, kind}`); saving sends the public ones to the
// account (`public_interests_set {ids, custom: [{tag, check_id}]}`, accounts only) and writes
// the private ones into the end-to-end encrypted private profile (shared field `interests`,
// `profile_private_interests_set`, keeping the other shared fields). Your own interests are read
// after sign-in (`me` → account.interests, `profile` → shared.interests); a connection's public
// ones come with the connections rows, their private ones with `private_profile_refresh
// {peer_id}`, at most every five minutes per person.
//
// Web counterparts: frontend/src/lib/backend/real.ts (interests, refreshOwnInterests,
// refreshPeerInterests, rememberPerson), frontend/src/lib/backend/types.ts (InterestsBackend)
import Foundation

extension LiveSession {
    /// Web `PEER_INTERESTS_MS`.
    public static let peerInterestsRefetch: TimeInterval = 5 * 60
    /// Web `PEER_INTERESTS_RETRY_MS`: after a failed read (no key yet, nothing published), try
    /// again sooner instead of waiting five minutes.
    public static let peerInterestsRetry: TimeInterval = 30

    /// Public interests need an account (guests share private ones only).
    public var publicInterestsAllowed: Bool { phase == .signedIn }

    /// The community-guidelines check of a custom tag, before it is added or made public.
    public func checkInterestTag(_ tag: String, visibility: InterestVisibility) async throws -> TagCheck {
        if visibility == .private { try await ensureGuestIdentity(.share) }
        let result = try await call("interest_check", ["tag": .string(Interests.normalizeTag(tag)), "kind": .string(visibility.rawValue)])
        guard result["ok"].bool == true else {
            return .rejected(reason: result["reason"].text ?? L10n.Interests.tagRejected, strike: result["strike"].bool == true)
        }
        if let curated = result["curated"].text { return .ok(curated: curated, tag: nil) }
        let checked = result["tag"].text ?? Interests.normalizeTag(tag)
        if visibility == .public, let id = result["check_id"].text { publicTagChecks[Interests.fold(checked)] = id }
        return .ok(curated: nil, tag: checked)
    }

    /// Save the whole list: public ones to the public profile, private ones into the encrypted
    /// private profile (merged with what else you share there).
    public func saveInterests(_ list: [OwnInterest]) async throws {
        let split = Interests.split(list)
        if phase == .signedIn {
            let wire = Interests.toWire(split.interests)
            let custom: [JSONValue] = wire.custom.map { tag in
                ["tag": .string(tag), "check_id": publicTagChecks[Interests.fold(tag)].map(JSONValue.string) ?? .null]
            }
            let result = try await call("public_interests_set", ["ids": .array(wire.ids.map(JSONValue.string)), "custom": .array(custom)])
            ownInterests = Interests.fromWire(result["interests"])
        } else if !split.interests.isEmpty {
            throw InterestError("Public interests need an account. Make them private or sign up.")
        }
        try await ensureGuestIdentity(.share)
        // Only this field: the core keeps everything else of the latest private profile.
        let saved = try await call("profile_private_interests_set", [
            "interests": split.privateInterests.isEmpty ? .null : Interests.wireJSON(split.privateInterests),
        ])["shared"]
        ownPrivateInterests = Interests.fromWire(saved["interests"])
        onChange?()
    }

    public func setPrivateFilterField(_ field: PeopleProfileField, profile: PeopleFilterProfile) async throws {
        try await ensureGuestIdentity(.share)
        let result = try await call("profile_private_filter_set", ["field": .string(field.rawValue), "value": profile.value(field)])
        ownPrivateFilterProfile = PeopleFilterProfile(wire: result["shared"]["filter_profile"])
        onChange?()
    }

    public func setPublicFilterProfile(_ profile: PeopleFilterProfile) async throws -> OwnPublicProfile {
        let fields: [String: JSONValue] = ["city": profile.value(.city), "gender": profile.value(.gender),
                                           "languages": profile.value(.languages)]
        return OwnPublicProfile(try await call("public_profile_set", ["filter_profile": .object(fields)]))
    }

    /// The own details People filters by, read again before they can be edited: saving replaces
    /// what is stored (web `filterDetails.load`, own-details.ts). Waits for the sign-in to be
    /// restored. "Not loaded" throws and never passes for "nothing stored": only nobody signed in
    /// and no guest identity does. Returns the public ones (accounts only).
    public func loadFilterDetails() async throws -> OwnPublicProfile? {
        await start()
        switch phase {
        case .signedOut:
            return nil
        case .guest:
            let shared = try await sharedProfile()
            guard phase == .guest else { throw CancellationError() }
            applyFilterDetails(shared)
            return nil
        case .signedIn:
            let account = status?.accountId
            let fields = try await publicProfile()
            let me = try await call("me")
            let shared = try await sharedProfile()
            guard phase == .signedIn, status?.accountId == account else { throw CancellationError() }
            ownInterests = Interests.fromWire((me["account"].isNull ? me : me["account"])["interests"])
            applyFilterDetails(shared)
            return fields
        case .starting, .lockedElsewhere, .failed:
            throw CoreError("device_storage_unavailable")
        }
    }

    private func applyFilterDetails(_ shared: JSONValue) {
        ownPrivateInterests = Interests.fromWire(shared["interests"])
        ownPrivateFilterProfile = PeopleFilterProfile(wire: shared["filter_profile"])
        onChange?()
    }

    /// Your own interests: public from the account (accounts only), private from your encrypted
    /// private profile. A failed read keeps what is shown: it says nothing about what is stored.
    public func refreshOwnInterests() async {
        if phase == .signedIn, let me = try? await call("me") {
            let account = me["account"].isNull ? me : me["account"]
            ownInterests = Interests.fromWire(account["interests"])
        } else if phase != .signedIn {
            ownInterests = []
        }
        if let shared = try? await sharedProfile() {
            ownPrivateInterests = Interests.fromWire(shared["interests"])
            ownPrivateFilterProfile = PeopleFilterProfile(wire: shared["filter_profile"])
            // The own private name comes with the same private profile (web real.ts signedIn).
            let name = shared["name"].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            ownPrivateName = name.isEmpty ? nil : name
            // About me: the text and home city for people you've met (end-to-end encrypted).
            applyOwnAbout(shared)
        }
        onChange?()
    }

    /// A connection's private interests come with their end-to-end encrypted private profile
    /// (opened on this device with the key from their peer card). Read at most every five
    /// minutes per person; failures (no key yet, nothing published) leave what was shown and are
    /// retried after 30 seconds.
    public func refreshPeerInterests() async {
        guard online else { return }
        let now = clock()
        let due = people.filter { $0.connected && now.timeIntervalSince(peerInterestsAt[$0.coreId] ?? .distantPast) > Self.peerInterestsRefetch }
        var changed = false
        for person in due {
            peerInterestsAt[person.coreId] = now
            guard let result = try? await call("private_profile_refresh", ["peer_id": .string(person.coreId)]) else {
                peerInterestsAt[person.coreId] = now.addingTimeInterval(Self.peerInterestsRetry - Self.peerInterestsRefetch)
                continue
            }
            let fields = PeopleFilterProfile(wire: result["shared"]["filter_profile"])
            if let index = people.firstIndex(where: { $0.coreId == person.coreId }),
               people[index].privateFilterProfile != fields {
                people[index].privateFilterProfile = fields
                changed = true
            }
            let keys = Interests.fromWire(result["shared"]["interests"])
            if let index = people.firstIndex(where: { $0.coreId == person.coreId }), people[index].privateInterests != keys {
                people[index].privateInterests = keys
                changed = true
            }
            // Their "about me" and home city for people they've met (About me).
            let about = OwnAbout.note(result["shared"]).nilIfEmpty
            let city = OwnAbout.homeCity(result["shared"]).nilIfEmpty
            if let index = people.firstIndex(where: { $0.coreId == person.coreId }),
               people[index].privateAbout != about || people[index].privateHomeCity != city {
                people[index].privateAbout = about
                people[index].privateHomeCity = city
                changed = true
            }
            // Where they are now, if they share it with people they've met (people-location.md).
            let now = OwnLocation.Shown.from(wire: result["shared"]["location"])?.city
            if let index = people.firstIndex(where: { $0.coreId == person.coreId }), people[index].sharedCity != now {
                people[index].sharedCity = now
                changed = true
            }
            // Their About me story's private items (AboutStory.swift).
            let story = StoryItem.list(result["shared"]["story"], visibility: .met)
            if let index = people.firstIndex(where: { $0.coreId == person.coreId }), people[index].privateStory != story {
                people[index].privateStory = story
                changed = true
            }
        }
        if changed { onChange?() }
    }

    /// Your own about-me text and home city from your private profile.
    func applyOwnAbout(_ shared: JSONValue) {
        ownPrivateAbout = OwnAbout.note(shared).nilIfEmpty
        ownPrivateHomeCity = OwnAbout.homeCity(shared).nilIfEmpty
    }

    /// Sign out: none of your or anyone's interests stay in memory.
    func forgetInterests() {
        ownInterests = []
        ownPrivateInterests = []
        ownPrivateName = nil
        ownPrivateAbout = nil
        ownPrivateHomeCity = nil
        publicTagChecks = [:]
        peerInterestsAt = [:]
        signupInterestsStep = false
        signupPeopleStep = false
    }
}
