// Profile backgrounds on the live core (docs/specs/profile-images.md "Backgrounds"; signed-up
// accounts only). Own backgrounds: `profile_background_status {person: "me"}` and both sizes
// through `CoreClient.profileBackground` after sign-in; `profile_background_set` (checked once;
// the core encrypts the private one and shares it through peer cards), `profile_background_crop`
// (reposition only) and `profile_background_remove` from the pickers. People's backgrounds: after
// each connections refresh, the status per person (cheap) and the card size only when the shown
// picture changed (a connection's private one, else the public one, else none); the header size
// loads when their profile opens.
//
// Web counterparts: frontend/src/lib/backend/real-backgrounds.ts (refreshOwnBackgrounds,
// refreshPeerBackgrounds, loadHeader, forgetBackgrounds, profileBackgrounds)
import Foundation

/// One person's shown background on this device, keyed by the picture (crops change without a
/// new download).
struct PeerBackground: Equatable, Sendable {
    var key: String
    var kind: BackgroundKind?
    var background: ProfileBackground?
    /// The header size was fetched (or is being fetched).
    var header: Bool
}

extension LiveSession: ProfileBackgroundBackend {
    /// Only signed-up accounts have backgrounds.
    public var profileBackgroundsAvailable: Bool { phase == .signedIn }

    /// A background still loading is not one the sheet can reposition or remove yet.
    public func currentBackground(_ kind: BackgroundKind) -> ProfileBackground? {
        ownBackgrounds[kind].flatMap { $0.isLoading ? nil : $0 }
    }

    /// The own profile: the private background (what people you've met see), else the public one.
    public var ownBackground: ProfileBackground? {
        guard phase == .signedIn else { return nil }
        return ownBackgrounds[.private] ?? ownBackgrounds[.public]
    }

    /// The own public background (the public view of your profile).
    public var ownPublicBackground: ProfileBackground? { phase == .signedIn ? ownBackgrounds[.public] : nil }

    public func setBackground(_ kind: BackgroundKind, _ picture: PreparedBackground, crop: BackgroundCrop) async throws -> Bool {
        guard phase == .signedIn else { throw CoreError("403: account_required") }
        let result: JSONValue
        if kind == .private {
            // Checked for nudity on this device only (the app's hook, which also adds App Attest
            // proof); the core sends digests and ciphertext, never the picture.
            guard let privateBackgroundEvidence else { throw CoreError("503: image_check_unavailable") }
            var args: [String: JSONValue] = ["card": .string(picture.card.base64EncodedString()), "crop": crop.wire]
            if let evidence = try await privateBackgroundEvidence(picture) { args["evidence"] = evidence }
            result = try await call("private_profile_background_set_checked", .object(args), bytes: picture.header)
        } else {
            var args: JSONValue = ["kind": .string(kind.rawValue),
                                   "card": .string(picture.card.base64EncodedString()), "crop": crop.wire]
            if let source = picture.aiProvenance { args["ai_provenance"] = .string(source.rawValue) }
            result = try await call("profile_background_set", args, bytes: picture.header)
        }
        let ai = result["ai"].bool == true
        setOwnBackground(kind, ProfileBackground(card: profileImageStore.add(picture.card, name: "me-background-\(kind.rawValue)-card"), // i18n-ignore: image cache key
                                                 header: profileImageStore.add(picture.header, name: "me-background-\(kind.rawValue)-header"), // i18n-ignore: image cache key
                                                 crop: crop, ai: ai))
        // Its key is learnt at the next check (one more download then).
        ownMediaSync.backgroundKeys[kind] = nil
        return ai
    }

    public func repositionBackground(_ kind: BackgroundKind, crop: BackgroundCrop) async throws {
        try await call("profile_background_crop", ["kind": .string(kind.rawValue), "crop": crop.wire])
        if var background = ownBackgrounds[kind] {
            background.crop = crop
            ownBackgrounds[kind] = background
            onChange?()
        }
    }

    public func removeBackground(_ kind: BackgroundKind) async throws {
        try await call("profile_background_remove", ["kind": .string(kind.rawValue)])
        setOwnBackground(kind, nil)
    }

    func setOwnBackground(_ kind: BackgroundKind, _ background: ProfileBackground?) {
        if let old = ownBackgrounds[kind], old.header != background?.header {
            profileImageStore.remove(old.header)
            profileImageStore.remove(old.card)
        }
        ownBackgrounds[kind] = background
        onChange?()
    }

    /// The account's own backgrounds: after sign-in, every few minutes and when the app comes
    /// back (another own device may have replaced them; docs/specs/profile-images.md "Own
    /// devices"). Each downloads only when it changed; a private one that is pending or fails
    /// shows as loading and is asked for again with backoff, never replaced by the public one.
    public func refreshOwnBackgrounds() async {
        guard phase == .signedIn else { return }
        let generation = imageGeneration
        let account = status?.accountId
        guard let json = try? await call("profile_background_status", ["person": "me"]) else { return }
        let status = ProfileBackgroundStatus(json)
        func load(_ kind: BackgroundKind, crop: BackgroundCrop, ai: Bool) async -> (card: Data, header: Data, crop: BackgroundCrop, ai: Bool)? {
            guard let card = try? await client.profileBackground(person: "me", kind: kind.rawValue, size: "card"),
                  let header = try? await client.profileBackground(person: "me", kind: kind.rawValue, size: "header") else { return nil }
            return (card, header, crop, ai)
        }
        let keys: [BackgroundKind: String] = [
            .private: status.privateBackground?.key, .public: status.publicBackground.map { String($0.version) },
        ].compactMapValues { $0 }
        func due(_ kind: BackgroundKind) -> Bool {
            guard let key = keys[kind] else { return false }
            return ownBackgrounds[kind] == nil || ownBackgrounds[kind]?.isLoading == true || ownMediaSync.backgroundKeys[kind] != key
        }
        var priv: (card: Data, header: Data, crop: BackgroundCrop, ai: Bool)?
        var pub: (card: Data, header: Data, crop: BackgroundCrop, ai: Bool)?
        let needPrivate = due(.private), needPublic = due(.public)
        if needPrivate, let item = status.privateBackground { priv = await load(.private, crop: item.crop, ai: item.ai) }
        if needPublic, let item = status.publicBackground { pub = await load(.public, crop: item.crop, ai: item.ai) }
        // Signed out (or another account) meanwhile: drop what arrived.
        guard generation == imageGeneration, phase == .signedIn, self.status?.accountId == account else { return }
        func stored(_ kind: BackgroundKind, _ loaded: (card: Data, header: Data, crop: BackgroundCrop, ai: Bool)) -> ProfileBackground {
            ProfileBackground(card: profileImageStore.add(loaded.card, name: "me-background-\(kind.rawValue)-card"), // i18n-ignore: image cache key
                              header: profileImageStore.add(loaded.header, name: "me-background-\(kind.rawValue)-header"), // i18n-ignore: image cache key
                              crop: loaded.crop, ai: loaded.ai)
        }
        var pending = status.pending
        if let item = status.privateBackground {
            if let priv {
                setOwnBackground(.private, stored(.private, priv))
                ownMediaSync.backgroundKeys[.private] = item.key
            } else if needPrivate {
                // It exists but didn't download (yet).
                setOwnBackground(.private, .loading)
                ownMediaSync.backgroundKeys[.private] = nil
                pending = true
            } else if var shown = ownBackgrounds[.private], shown.crop != item.crop || shown.ai != item.ai {
                // Same picture: a reposition on another device only moves the crops.
                shown.crop = item.crop
                shown.ai = item.ai
                ownBackgrounds[.private] = shown
                onChange?()
            }
        } else {
            setOwnBackground(.private, pending ? .loading : nil)
            ownMediaSync.backgroundKeys[.private] = nil
        }
        if status.publicBackground == nil {
            setOwnBackground(.public, nil)
            ownMediaSync.backgroundKeys[.public] = nil
        } else if let pub {
            setOwnBackground(.public, stored(.public, pub))
            ownMediaSync.backgroundKeys[.public] = keys[.public]
        }
        ownMediaSync.backgroundRetry?.cancel()
        ownMediaSync.backgroundRetry = nil
        if pending {
            ownMediaSync.backgroundRetry = retryLater(ownMediaSync.backgroundAttempt) { await $0.refreshOwnBackgrounds() }
            ownMediaSync.backgroundAttempt += 1
        } else {
            ownMediaSync.backgroundAttempt = 0
        }
    }

    /// Starts a people refresh (or queues one after the running refresh).
    func refreshPeerBackgroundsLater() {
        guard online else { return }
        if peerBackgroundRefresh != nil { peerBackgroundAgain = true; return }
        peerBackgroundRefresh = Task { [weak self] in
            await self?.refreshPeerBackgrounds()
            guard let self else { return }
            self.peerBackgroundRefresh = nil
            if self.peerBackgroundAgain {
                self.peerBackgroundAgain = false
                self.refreshPeerBackgroundsLater()
            }
        }
    }

    /// People's shown backgrounds: status per person, the card size only when the picture changed.
    public func refreshPeerBackgrounds() async {
        guard online else { return }
        for person in people { await refreshPeerBackground(person.coreId) }
        // A connection's newer private background still on its way: ask again with backoff.
        let loading = peerBackgrounds.values.contains { $0.background?.isLoading == true }
        ownMediaSync.peerBackgroundRetry?.cancel()
        ownMediaSync.peerBackgroundRetry = nil
        if loading {
            ownMediaSync.peerBackgroundRetry = retryLater(ownMediaSync.peerBackgroundAttempt) { $0.refreshPeerBackgroundsLater() }
            ownMediaSync.peerBackgroundAttempt += 1
        } else {
            ownMediaSync.peerBackgroundAttempt = 0
        }
    }

    /// One real person: their status, and the card size when the shown picture changed.
    func refreshPeerBackground(_ coreId: String) async {
        let generation = imageGeneration
        // Not reachable now: keep what is shown and try again on a later refresh.
        guard let json = try? await call("profile_background_status", ["person": .string(coreId)]),
              generation == imageGeneration else { return }
        let status = ProfileBackgroundStatus(json)
        var entry = peerBackgrounds[coreId]
        // A new picture (or a public reposition, which bumps the version) downloads again; a
        // private reposition only moves the crops.
        if entry == nil || entry?.key != status.shownKey || entry?.background?.isLoading == true {
            var card: String?
            if let kind = status.shownKind,
               let bytes = try? await client.profileBackground(person: coreId, kind: kind.rawValue, size: "card") {
                card = profileImageStore.add(bytes, name: "peer-\(coreId)-background-\(kind.rawValue)-card") // i18n-ignore: image cache key
            }
            guard generation == imageGeneration else {
                profileImageStore.remove(card)
                return
            }
            forget(peerBackgrounds[coreId])
            // Their newer private background is on its way, or it didn't download: loading,
            // never their public one.
            let loading = status.pending || (status.shownKind == .private && card == nil)
            entry = PeerBackground(key: status.shownKey, kind: card == nil ? nil : status.shownKind,
                                   background: card.map { ProfileBackground(card: $0, header: $0, crop: status.shownCrop, ai: status.shownAi) }
                                       ?? (loading ? .loading : nil),
                                   header: false)
        } else if var background = entry?.background {
            background.crop = status.shownCrop
            background.ai = status.shownAi
            entry?.background = background
        }
        peerBackgrounds[coreId] = entry
        applyPeerBackground(coreId)
    }

    /// The sharp header size of a person's background, once their profile opens (the card shows
    /// meanwhile). `personId` is "acct:<core id>"; others are ignored.
    public func loadBackgroundHeader(_ personId: String) async {
        guard personId.hasPrefix(LiveMirror.personPrefix), online else { return }
        let coreId = String(personId.dropFirst(LiveMirror.personPrefix.count))
        // Opened before the People refresh reached them (a post's author, a link): ask now.
        await refreshPeerBackground(coreId)
        guard let entry = peerBackgrounds[coreId], entry.background != nil, let kind = entry.kind, !entry.header else { return }
        peerBackgrounds[coreId]?.header = true
        let generation = imageGeneration
        guard let bytes = try? await client.profileBackground(person: coreId, kind: kind.rawValue, size: "header") else {
            peerBackgrounds[coreId]?.header = false
            return
        }
        guard generation == imageGeneration, peerBackgrounds[coreId]?.key == entry.key,
              var background = peerBackgrounds[coreId]?.background else { return }
        let header = profileImageStore.add(bytes, name: "peer-\(coreId)-background-\(kind.rawValue)-header") // i18n-ignore: image cache key
        if background.header != background.card { profileImageStore.remove(background.header) }
        background.header = header
        peerBackgrounds[coreId]?.background = background
        applyPeerBackground(coreId)
    }

    /// Public directory and post-author routes have no entry in the local People list.
    public func loadPublicProfileBackground(_ coreId: String) async -> ProfileBackground? {
        guard online else { return nil }
        let generation = imageGeneration
        guard let json = try? await call("profile_background_status", ["person": .string(coreId)]) else { return nil }
        let status = ProfileBackgroundStatus(["public": json["public"]])
        guard generation == imageGeneration, !Task.isCancelled else { return nil }
        if let cached = publicProfileBackgrounds[coreId], cached.key == status.shownKey { return cached.background }
        guard status.shownKind == .public else {
            forget(publicProfileBackgrounds.removeValue(forKey: coreId))
            return nil
        }
        guard let bytes = try? await client.profileBackground(person: coreId, kind: "public", size: "header"),
              generation == imageGeneration, !Task.isCancelled else { return nil }
        if let cached = publicProfileBackgrounds[coreId], cached.key == status.shownKey { return cached.background }
        let path = profileImageStore.add(bytes, name: "public-\(coreId)-background-header") // i18n-ignore: image cache key
        let background = ProfileBackground(card: path, header: path, crop: status.shownCrop, ai: status.shownAi)
        forget(publicProfileBackgrounds[coreId])
        publicProfileBackgrounds[coreId] = PeerBackground(key: status.shownKey, kind: .public, background: background, header: true)
        return background
    }

    private func applyPeerBackground(_ coreId: String) {
        guard let index = people.firstIndex(where: { $0.coreId == coreId }) else { return }
        // No background (or it was removed): nil shows the default style.
        let background = peerBackgrounds[coreId]?.background
        if people[index].background != background {
            people[index].background = background
            onChange?()
        }
    }

    private func forget(_ entry: PeerBackground?) {
        guard let background = entry?.background, !background.isLoading else { return }
        profileImageStore.remove(background.card)
        if background.header != background.card { profileImageStore.remove(background.header) }
    }

    /// Sign out: no own or people's backgrounds stay on this device (called from
    /// `forgetProfileImages`, which bumps `imageGeneration`).
    func forgetBackgrounds() {
        peerBackgroundRefresh?.cancel()
        peerBackgroundRefresh = nil
        peerBackgroundAgain = false
        for background in ownBackgrounds.values {
            profileImageStore.remove(background.card)
            profileImageStore.remove(background.header)
        }
        ownBackgrounds = [:]
        for entry in peerBackgrounds.values { forget(entry) }
        peerBackgrounds = [:]
        for entry in publicProfileBackgrounds.values { forget(entry) }
        publicProfileBackgrounds = [:]
    }
}
