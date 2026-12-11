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
    var kind: ProfileImageKind?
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

    /// The own top-bar avatar keeps the small size; the profile circle (medium) and full screen
    /// (large) come from `profileImagePath`, seeded here with the sizes this device just made.
    public func setProfileImage(_ kind: ProfileImageKind, _ photo: PreparedProfilePicture) async throws -> Bool {
        guard phase == .signedIn else { throw CoreError("403: account_required") }
        var args: [String: JSONValue] = ["kind": .string(kind.rawValue),
                                         "small": .string(photo.small.base64EncodedString()),
                                         "medium": .string(photo.medium.base64EncodedString())]
        // A verified person's new private picture: compared with the verified one on this device
        // first (docs/specs/profile-verification.md "Changing the picture"); only a clear match
        // keeps the badge. The upload goes ahead either way.
        if kind == .private, ownProfileImages[.private] != nil, let compare = comparePictures {
            if verification == nil { await refreshVerification() }
            if verification?.state == .verified, let old = try? await verificationPhoto(),
               await compare(old, photo.large) == "same" {
                args["same_person"] = .string(VerificationMethod.apple)
            }
        }
        let result = try await call("profile_image_set", .object(args), bytes: photo.large)
        let ai = kind == .public && result["ai"].bool == true
        let path = profileImageStore.add(photo.small, name: "me-\(kind.rawValue)")
        setOwnImage(kind, OwnProfileImage(path: path, ai: ai, sizes: 3))
        sizedProfileImages[Self.sizedKey("me", path, .medium)] = profileImageStore.add(photo.medium, name: "me-\(kind.rawValue)-medium")
        sizedProfileImages[Self.sizedKey("me", path, .large)] = profileImageStore.add(photo.large, name: "me-\(kind.rawValue)-large")
        // The badge follows the picture only when it was the same file or clearly the same person.
        if kind == .private {
            let outcome = PictureVerification(rawValue: result["verification"].string ?? "none") ?? .none
            await refreshVerification()
            onPictureReplaced?(outcome)
        }
        return ai
    }

    /// Reposition crops the saved picture's large size again (docs/specs/profile-images.md "Crop before upload").
    public func largeProfileImage(_ kind: ProfileImageKind) async -> Data? {
        guard let shown = ownProfileImages[kind]?.path,
              let path = await profileImagePath(person: "me", shown: shown, size: .large) else { return nil }
        return profileImageStore.data(path)
    }

    public func removeProfileImage(_ kind: ProfileImageKind) async throws {
        try await call("profile_image_remove", ["kind": .string(kind.rawValue)])
        setOwnImage(kind, nil)
        if kind == .private { await refreshVerification() }
    }

    func setOwnImage(_ kind: ProfileImageKind, _ image: OwnProfileImage?) {
        let old = ownProfileImages[kind]
        if let old, old.path != image?.path {
            profileImageStore.remove(old.path)
            dropSizedProfileImages(shown: old.path)
        }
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
        if status.hasPrivate { privateThumb = try? await client.profileImage(person: "me", kind: "private", size: "small") }
        if status.publicImage != nil { publicThumb = try? await client.profileImage(person: "me", kind: "public", size: "small") }
        // Signed out (or another account) meanwhile: drop what arrived.
        guard generation == imageGeneration, phase == .signedIn, self.status?.accountId == account else { return }
        setOwnImage(.private, privateThumb.map {
            OwnProfileImage(path: profileImageStore.add($0, name: "me-private"), ai: false, sizes: status.privateSizes ?? 2)
        })
        setOwnImage(.public, publicThumb.map {
            OwnProfileImage(path: profileImageStore.add($0, name: "me-public"), ai: status.publicImage?.ai == true,
                            sizes: status.publicSizes ?? 2)
        })
        await refreshVerification()
    }

    public func profileThumbnailKey(_ person: LivePerson) -> String? {
        guard let entry = peerImages[person.coreId], entry.path == person.picture, entry.kind != nil else { return nil }
        return entry.key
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
        let renderClock = ContinuousClock()
        var lastUpdate = renderClock.now
        var changed = false
        for person in people where accountId == nil || person.coreId == accountId {
            let known = peerImages[person.coreId]
            guard let json = try? await call("profile_image_status", ["person": .string(person.coreId)]) else {
                // Not reachable now: keep what is shown and try again on a later refresh.
                continue
            }
            guard generation == imageGeneration else { return }
            let status = ProfileImageStatus(json)
            let privateVersion = json["private_revision"].text ?? peerPrivateImageVersions[person.coreId]
            let key = status.shownKind == .private
                ? "private:" + (privateVersion ?? "")
                : status.shownKey
            var entry = known
            let stale = status.shownKind == .private && privateVersion == nil
                && (known.map { clock().timeIntervalSince($0.at) > Self.peerImageRefetch } ?? false)
            if known == nil || known?.key != key || stale {
                var path: String?
                if let kind = status.shownKind,
                   let thumb = try? await client.profileImage(person: person.coreId, kind: kind.rawValue, size: "small") {
                    path = profileImageStore.add(thumb, name: "peer-\(person.coreId)-\(kind.rawValue)")
                }
                guard generation == imageGeneration else {
                    profileImageStore.remove(path)
                    return
                }
                if path == nil, status.shownKind != nil, known?.key == key { continue }
                if let old = known?.path, old != path {
                    profileImageStore.remove(old)
                    dropSizedProfileImages(shown: old)
                }
                entry = PeerProfileImage(key: key, path: path, ai: status.shownAi, at: clock(), kind: status.shownKind)
                peerImages[person.coreId] = status.shownKind == nil || path != nil ? entry : nil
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
                if lastUpdate.duration(to: renderClock.now) >= .milliseconds(150) {
                    onChange?()
                    lastUpdate = renderClock.now
                    changed = false
                }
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
        for path in sizedProfileImages.values { profileImageStore.remove(path) }
        sizedProfileImages = [:]
        for task in sizedProfileImageLoads.values { task.cancel() }
        sizedProfileImageLoads = [:]
        peerPrivateImageVersions = [:]
        signupPhotoStep = nil
        signupBackgroundStep = false
        signupInterestsStep = false
        signupPeopleStep = false
        forgetBackgrounds()
        verification = nil
    }

    /// The next signup step in `SignupSteps.order`: private photo → public photo → backgrounds
    /// (LiveProfileBackgrounds.swift) → interests (LiveInterests.swift).
    // MARK: Sizes (docs/specs/profile-images.md "Sizes"; web profileImages.sized)

    static func sizedKey(_ person: String, _ shown: String, _ size: ProfileImageSize) -> String {
        "\(person)|\(shown)|\(size.rawValue)"
    }

    /// An own picture saved before the three sizes: the own profile shows the upload-again line.
    public var ownPictureLegacy: Bool { ownProfileImages.values.contains { $0.legacy } }

    /// The store path of a bigger size of a shown picture, loaded once and cached: `person` is
    /// "me" or a person id ("acct:<id>" or the core id), `shown` the small path the avatar shows
    /// now (it picks the own picture's kind; a replaced picture gives nil). Small returns `shown`.
    public func profileImagePath(person: String, shown: String, size: ProfileImageSize) async -> String? {
        if size == .small { return shown }
        let key = Self.sizedKey(person, shown, size)
        if let cached = sizedProfileImages[key] { return cached }
        if let loading = sizedProfileImageLoads[key] { return await loading.value }
        let target: (person: String, kind: ProfileImageKind)?
        if person == "me" {
            target = ProfileImageKind.allCases.first { ownProfileImages[$0]?.path == shown }.map { ("me", $0) }
        } else {
            let coreId = person.hasPrefix("acct:") ? String(person.dropFirst(5)) : person
            let entry = peerImages[coreId]
            target = entry?.path == shown ? entry?.kind.map { (coreId, $0) } : nil
        }
        guard let target else { return nil }
        let generation = imageGeneration
        let loading = Task<String?, Never> { [weak self] in
            guard let self else { return nil }
            defer { sizedProfileImageLoads[key] = nil }
            guard let data = try? await client.profileImage(person: target.person, kind: target.kind.rawValue,
                                                            size: size.rawValue),
                  !Task.isCancelled, generation == imageGeneration,
                  profileImageStore.data(shown) != nil else { return nil }
            let path = profileImageStore.add(data, name: "\(target.person)-\(target.kind.rawValue)-\(size.rawValue)")
            sizedProfileImages[key] = path
            return path
        }
        sizedProfileImageLoads[key] = loading
        return await loading.value
    }

    func dropSizedProfileImages(shown: String) {
        for (key, path) in sizedProfileImages where key.split(separator: "|").dropFirst().first.map(String.init) == shown {
            sizedProfileImages[key] = nil
            profileImageStore.remove(path)
        }
    }

    public func nextSignupPhotoStep() {
        let current: SignupStep = signupBackgroundStep ? .background
            : signupPhotoStep == .public ? .publicPhoto : .privateProfile
        let next = SignupSteps.next(after: current)
        signupPhotoStep = next == .publicPhoto ? .public : next == .privateProfile ? .private : nil
        signupBackgroundStep = next == .background
        if next == .interests { signupInterestsStep = true }
    }
}
