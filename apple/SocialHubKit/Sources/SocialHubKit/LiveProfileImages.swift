// Profile images on the live core (signed-up accounts only; guests have none and their own
// avatar is the person icon). Own images: `profile_image_status {person: "me"}` and the thumbs
// through `CoreClient.profileImage` after sign-in; `profile_image_set` (the server checks it
// once; the core encrypts the private one) and `profile_image_remove` from the pickers. People's
// pictures: after each connections refresh, `profile_image_status` per person (cheap) and a
// thumb only when the shown picture changed. Private thumbnail revisions come from the peer
// cards. The five-minute refresh also handles older cards and public profile updates.
//
// Web counterparts: frontend/src/lib/backend/real.ts (profileImages, refreshOwnImages,
// applyOwnAvatar, refreshPeerImages, forgetProfileImages)
import Foundation

/// One person's shown picture on this device.
struct PeerProfileImage: Equatable, Sendable {
    var key: String
    var path: String?
    var ai: Bool
    var at: Date
}

extension LiveSession: ProfileImageBackend {
    /// Web `PEER_IMAGE_MS`.
    public static let peerImageRefetch: TimeInterval = 5 * 60

    /// Only signed-up accounts have profile images.
    public var profileImagesAvailable: Bool { phase == .signedIn }

    public func currentProfileImage(_ kind: ProfileImageKind) -> OwnProfileImage? { ownProfileImages[kind] }

    /// The own avatar: private, else public (AI label), else the generated avatar of the own key;
    /// the person icon before this device has an identity.
    public var ownAvatar: ProfileAvatar {
        ProfileAvatar.own(signedIn: phase == .signedIn, hasIdentity: status?.signingPublicKey != nil,
                          privatePath: ownProfileImages[.private]?.path,
                          publicPath: ownProfileImages[.public]?.path, publicAi: ownProfileImages[.public]?.ai ?? false)
    }

    public func setProfileImage(_ kind: ProfileImageKind, _ photo: PreparedProfilePhoto) async throws -> Bool {
        guard phase == .signedIn else { throw CoreError("403: account_required") }
        let result = try await call("profile_image_set", ["kind": .string(kind.rawValue),
                                                          "thumb": .string(photo.thumb.base64EncodedString())],
                                    bytes: photo.large)
        let ai = kind == .public && result["ai"].bool == true
        setOwnImage(kind, OwnProfileImage(path: profileImageStore.add(photo.thumb, name: "me-\(kind.rawValue)"), ai: ai))
        // A new private photo ends the profile verification (the server deletes it too).
        if kind == .private { await refreshVerification() }
        return ai
    }

    public func removeProfileImage(_ kind: ProfileImageKind) async throws {
        try await call("profile_image_remove", ["kind": .string(kind.rawValue)])
        setOwnImage(kind, nil)
        if kind == .private { await refreshVerification() }
    }

    func setOwnImage(_ kind: ProfileImageKind, _ image: OwnProfileImage?) {
        let old = ownProfileImages[kind]
        if let old, old.path != image?.path { profileImageStore.remove(old.path) }
        ownProfileImages[kind] = image
        onChange?()
    }

    /// The account's own images after sign-in (status, then the thumbs).
    public func refreshOwnProfileImages() async {
        guard phase == .signedIn else { return }
        let generation = imageGeneration
        let account = status?.accountId
        guard let json = try? await call("profile_image_status", ["person": "me"]) else { return }
        let status = ProfileImageStatus(json)
        var privateThumb: Data?
        var publicThumb: Data?
        if status.hasPrivate { privateThumb = try? await client.profileImage(person: "me", kind: "private", size: "thumb") }
        if status.publicImage != nil { publicThumb = try? await client.profileImage(person: "me", kind: "public", size: "thumb") }
        // Signed out (or another account) meanwhile: drop what arrived.
        guard generation == imageGeneration, phase == .signedIn, self.status?.accountId == account else { return }
        setOwnImage(.private, privateThumb.map { OwnProfileImage(path: profileImageStore.add($0, name: "me-private"), ai: false) })
        setOwnImage(.public, publicThumb.map {
            OwnProfileImage(path: profileImageStore.add($0, name: "me-public"), ai: status.publicImage?.ai == true)
        })
        await refreshVerification()
    }

    /// Starts a people refresh (or queues one after the running refresh).
    func refreshPeerImagesLater() {
        guard online else { return }
        if peerImageRefresh != nil { peerImageAgain = true; return }
        peerImageRefresh = Task { [weak self] in
            await self?.refreshPeerImages()
            guard let self else { return }
            self.peerImageRefresh = nil
            if self.peerImageAgain {
                self.peerImageAgain = false
                self.refreshPeerImagesLater()
            }
        }
    }

    /// People's shown pictures: status per person, the thumb only when the shown picture changed.
    public func refreshPeerImages(accountId: String? = nil) async {
        guard online else { return }
        let generation = imageGeneration
        var changed = false
        for person in people where accountId == nil || person.coreId == accountId {
            let known = peerImages[person.coreId]
            guard let json = try? await call("profile_image_status", ["person": .string(person.coreId)]) else {
                // Not reachable now: keep what is shown and try again on a later refresh.
                continue
            }
            guard generation == imageGeneration else { return }
            let status = ProfileImageStatus(json)
            let key = status.shownKind == .private
                ? "private:" + (peerPrivateImageVersions[person.coreId] ?? "")
                : status.shownKey
            var entry = known
            let stale = status.shownKind == .private && known.map { clock().timeIntervalSince($0.at) > Self.peerImageRefetch } ?? false
            if known == nil || known?.key != key || stale {
                var path: String?
                if let kind = status.shownKind,
                   let thumb = try? await client.profileImage(person: person.coreId, kind: kind.rawValue, size: "thumb") {
                    path = profileImageStore.add(thumb, name: "peer-\(person.coreId)-\(kind.rawValue)")
                }
                guard generation == imageGeneration else {
                    profileImageStore.remove(path)
                    return
                }
                if let old = known?.path, old != path { profileImageStore.remove(old) }
                entry = PeerProfileImage(key: key, path: path, ai: status.shownAi, at: clock())
                peerImages[person.coreId] = entry
            }
            guard let entry, let index = people.firstIndex(where: { $0.coreId == person.coreId }) else { continue }
            let ai = entry.path != nil && entry.ai
            // The badge belongs to the private photo: only while that photo is what we show.
            let verified = status.shownKind == .private && entry.path != nil ? status.verified : nil
            if people[index].picture != entry.path || people[index].pictureAi != ai || people[index].verified != verified {
                people[index].picture = entry.path
                people[index].pictureAi = ai
                people[index].verified = verified
                changed = true
            }
        }
        if changed { onChange?() }
    }

    /// Sign out: no own or people's pictures stay on this device.
    func forgetProfileImages() {
        imageGeneration += 1
        peerImageRefresh?.cancel()
        peerImageRefresh = nil
        peerImageAgain = false
        for image in ownProfileImages.values { profileImageStore.remove(image.path) }
        ownProfileImages = [:]
        for image in peerImages.values { profileImageStore.remove(image.path) }
        peerImages = [:]
        peerPrivateImageVersions = [:]
        signupPhotoStep = nil
        signupBackgroundStep = false
        signupInterestsStep = false
        forgetBackgrounds()
        verification = nil
    }

    /// The next signup step in `SignupSteps.order`: private photo → public photo → backgrounds
    /// (LiveProfileBackgrounds.swift) → interests (LiveInterests.swift).
    public func nextSignupPhotoStep() {
        let current: SignupStep = signupBackgroundStep ? .background
            : signupPhotoStep == .public ? .publicPhoto : .privateProfile
        let next = SignupSteps.next(after: current)
        signupPhotoStep = next == .publicPhoto ? .public : next == .privateProfile ? .private : nil
        signupBackgroundStep = next == .background
        if next == .interests { signupInterestsStep = true }
    }
}
