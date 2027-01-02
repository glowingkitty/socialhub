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
    /// Their private picture is on its way (pending, or it didn't download): the loading fill.
    var loading = false
}

/// Own devices (docs/specs/profile-images.md "Own devices"; web real.ts `ownPrivateKey`,
/// `ownRetry`): what the shown own pictures and backgrounds are, so nothing downloads again
/// until they change, and the retries while a private one is pending.
struct OwnMediaSync {
    var privateKey: String?
    var publicVersion: Int?
    var backgroundKeys: [BackgroundKind: String] = [:]
    var lastCheck = Date.distantPast
    var refreshingPhotos = false
    var imageRetry: Task<Void, Never>?
    var imageAttempt = 0
    var backgroundRetry: Task<Void, Never>?
    var backgroundAttempt = 0
    var peerImageRetry: Task<Void, Never>?
    var peerImageAttempt = 0
    var peerBackgroundRetry: Task<Void, Never>?
    var peerBackgroundAttempt = 0

    mutating func cancel() {
        for task in [imageRetry, backgroundRetry, peerImageRetry, peerBackgroundRetry] { task?.cancel() }
        self = OwnMediaSync()
    }
}

/// Only the two own thumbnails used for first paint. The vault is encrypted and device-local.
private struct OwnPhotoSnapshot: Codable, Equatable, Sendable {
    struct Photo: Codable, Equatable, Sendable {
        let bytes: Data
        let ai: Bool
        let sizes: Int
    }
    let account: String
    let privatePhoto: Photo?
    let publicPhoto: Photo?
    let privateKey: String?
    let publicVersion: Int?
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
                          publicPath: ownProfileImages[.public]?.path, publicAi: ownProfileImages[.public]?.ai ?? false,
                          privatePending: ownPrivateImagePending)
    }

    /// The own top-bar avatar keeps the small size; the profile circle (medium) and full screen
    /// (large) come from `profileImagePath`, seeded here with the sizes this device just made.
    public func setProfileImage(_ kind: ProfileImageKind, _ photo: PreparedProfilePicture) async throws -> Bool {
        try await setProfileImage(kind, photo, samePicture: false)
    }

    /// `samePicture`: Reposition keeps it the same picture (no past picture, likes kept;
    /// docs/specs/profile-picture-history.md).
    public func setProfileImage(_ kind: ProfileImageKind, _ photo: PreparedProfilePicture, samePicture: Bool) async throws -> Bool {
        guard phase == .signedIn else { throw CoreError("403: account_required") }
        var args: [String: JSONValue] = ["kind": .string(kind.rawValue),
                                         "small": .string(photo.small.base64EncodedString()),
                                         "medium": .string(photo.medium.base64EncodedString())]
        if kind == .public, let source = photo.aiProvenance { args["ai_provenance"] = .string(source.rawValue) }
        if samePicture, ownProfileImages[kind] != nil {
            // Reposition: the same picture in a new crop (no past picture, likes kept).
            args["same_picture"] = .bool(true)
        }
        if kind == .private {
            guard let privatePhotoEvidence else { throw CoreError("503: image_check_unavailable") }
            if let evidence = try await privatePhotoEvidence(photo) { args["evidence"] = evidence }
        }
        let operation = kind == .private ? "private_profile_image_set_checked" : "profile_image_set"
        let result = try await call(operation, .object(args), bytes: photo.large)
        let ai = kind == .public && result["ai"].bool == true
        let path = profileImageStore.add(photo.small, name: "me-\(kind.rawValue)")
        setOwnImage(kind, OwnProfileImage(path: path, ai: ai, sizes: 3))
        // Uploaded here: shown at once; its key is learnt at the next check (one more download).
        if kind == .private {
            ownPrivateImagePending = false
            ownMediaSync.privateKey = nil
        } else {
            ownMediaSync.publicVersion = nil
        }
        sizedProfileImages[Self.sizedKey("me", path, .medium)] = profileImageStore.add(photo.medium, name: "me-\(kind.rawValue)-medium") // i18n-ignore: image cache key
        sizedProfileImages[Self.sizedKey("me", path, .large)] = profileImageStore.add(photo.large, name: "me-\(kind.rawValue)-large") // i18n-ignore: image cache key
        persistOwnPhotos()
        return ai
    }

    public func privatePhotoAttestChallenge(keyID: String) async throws -> JSONValue {
        try await call("private_photo_attest_challenge", ["key_id": .string(keyID)])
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
        if kind == .private {
            ownPrivateImagePending = false
            ownMediaSync.privateKey = nil
        } else {
            ownMediaSync.publicVersion = nil
        }
        persistOwnPhotos()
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

    func restoreOwnPhotos(account: String) async -> Bool {
        guard let vault = ownPhotoVault else { return false }
        let generation = imageGeneration
        let cached = await Task.detached(priority: .userInitiated) {
            vault.load().flatMap { try? JSONDecoder().decode(OwnPhotoSnapshot.self, from: $0) }
        }.value
        guard generation == imageGeneration, let cached, cached.account == account else { return false }
        for (kind, photo) in [(ProfileImageKind.private, cached.privatePhoto), (.public, cached.publicPhoto)] {
            if let photo {
                let path = profileImageStore.add(photo.bytes, name: "me-\(kind.rawValue)")
                ownProfileImages[kind] = OwnProfileImage(path: path, ai: photo.ai, sizes: photo.sizes)
            }
        }
        ownMediaSync.privateKey = cached.privateKey
        ownMediaSync.publicVersion = cached.publicVersion
        return !ownProfileImages.isEmpty
    }

    private func persistOwnPhotos() {
        guard let account = status?.accountId, let vault = ownPhotoVault else { return }
        func photo(_ kind: ProfileImageKind) -> OwnPhotoSnapshot.Photo? {
            guard let image = ownProfileImages[kind], let bytes = profileImageStore.data(image.path) else { return nil }
            return OwnPhotoSnapshot.Photo(bytes: bytes, ai: image.ai, sizes: image.sizes)
        }
        let snapshot = OwnPhotoSnapshot(account: account, privatePhoto: photo(.private), publicPhoto: photo(.public),
                                        privateKey: ownMediaSync.privateKey, publicVersion: ownMediaSync.publicVersion)
        let previous = ownPhotoWrite
        ownPhotoWrite = Task.detached(priority: .utility) {
            await previous?.value
            if snapshot.privatePhoto == nil && snapshot.publicPhoto == nil {
                vault.clear()
            } else if let bytes = try? JSONEncoder().encode(snapshot) {
                try? vault.save(bytes)
            }
        }
    }

    /// Enqueue behind any previous save, so signing out cannot leave a photo behind.
    public func clearOwnPhotoCache() {
        guard let vault = ownPhotoVault else { return }
        let previous = ownPhotoWrite
        ownPhotoWrite = Task.detached(priority: .utility) {
            await previous?.value
            vault.clear()
        }
    }

    /// The account's own images: after sign-in, every few minutes and when the app comes back
    /// (another own device may have replaced them; docs/specs/profile-images.md "Own devices").
    /// A picture downloads only when it changed. A private one that is pending or fails to
    /// download shows as loading and is asked for again with backoff, never as the public one.
    public func refreshOwnProfileImages() async {
        guard phase == .signedIn, !ownMediaSync.refreshingPhotos else { return }
        ownMediaSync.refreshingPhotos = true
        defer { ownMediaSync.refreshingPhotos = false }
        let started = ContinuousClock.now
        ownMediaSync.lastCheck = clock()
        let generation = imageGeneration
        let original = ownProfileImages
        let account = status?.accountId
        guard let json = try? await call("profile_image_status", ["person": "me"]) else { return }
        let status = ProfileImageStatus(json)
        let needPrivate = status.hasPrivate && (ownProfileImages[.private] == nil || status.privateKey == nil
            || status.privateKey != ownMediaSync.privateKey)
        let needPublic = status.publicImage != nil && (ownProfileImages[.public] == nil
            || status.publicImage?.version != ownMediaSync.publicVersion)
        var privateThumb: Data?
        var publicThumb: Data?
        if needPrivate { privateThumb = try? await client.profileImage(person: "me", kind: "private", size: "small") }
        if needPublic { publicThumb = try? await client.profileImage(person: "me", kind: "public", size: "small") }
        // Signed out (or another account) meanwhile: drop what arrived.
        guard generation == imageGeneration, phase == .signedIn, self.status?.accountId == account, original == ownProfileImages else { return }
        var pending = status.pending
        if !status.hasPrivate {
            if !pending, SignupSteps.asksAgainForFacePhoto(lockdown: lockdownOn), signupPhotoStep == nil { signupPhotoStep = .private }
            setOwnImage(.private, nil)
            ownMediaSync.privateKey = nil
        } else if let privateThumb {
            setOwnImage(.private, OwnProfileImage(path: profileImageStore.add(privateThumb, name: "me-private"), ai: false,
                                                  sizes: status.privateSizes ?? 2))
            ownMediaSync.privateKey = status.privateKey
        } else if needPrivate {
            // Status confirmed a private image we could not validate as the cached one.
            setOwnImage(.private, nil)
            ownMediaSync.privateKey = nil
            pending = true
        }
        if status.publicImage == nil {
            setOwnImage(.public, nil)
            ownMediaSync.publicVersion = nil
        } else if let publicThumb {
            setOwnImage(.public, OwnProfileImage(path: profileImageStore.add(publicThumb, name: "me-public"),
                                                 ai: status.publicImage?.ai == true, sizes: status.publicSizes ?? 2))
            ownMediaSync.publicVersion = status.publicImage?.version
        }
        if ownPrivateImagePending != pending {
            ownPrivateImagePending = pending
            onChange?()
        }
        if original != ownProfileImages { persistOwnPhotos() }
        if privateThumb != nil || publicThumb != nil { recordStartup(.downloadedProfilePhoto, started: started) }
        scheduleOwnImageRetry(pending)
    }

    /// The own pictures and backgrounds again when due (`after` seconds since the last check).
    func refreshOwnMediaIfDue(after: TimeInterval = PrivateMediaLoading.ownRecheck) {
        guard phase == .signedIn, clock().timeIntervalSince(ownMediaSync.lastCheck) >= after else { return }
        ownMediaSync.lastCheck = clock()
        background {
            await self.refreshOwnProfileImages()
            await self.refreshOwnBackgrounds()
        }
    }

    /// One retry of `action` after the backoff for `attempt` (only with the real poll loop).
    func retryLater(_ attempt: Int, _ action: @escaping @MainActor (LiveSession) async -> Void) -> Task<Void, Never>? {
        guard autoPoll else { return nil }
        let sleep = self.sleep
        let delay = PrivateMediaLoading.retryDelay(attempt: attempt)
        return Task { [weak self] in
            do { try await sleep(delay) } catch { return }
            guard let self, !Task.isCancelled else { return }
            await action(self)
        }
    }

    private func scheduleOwnImageRetry(_ pending: Bool) {
        ownMediaSync.imageRetry?.cancel()
        ownMediaSync.imageRetry = nil
        guard pending else { ownMediaSync.imageAttempt = 0; return }
        ownMediaSync.imageRetry = retryLater(ownMediaSync.imageAttempt) { await $0.refreshOwnProfileImages() }
        ownMediaSync.imageAttempt += 1
    }

    /// The Apple app can mirror the already-opened thumbnail to its push extension.
    public var notificationProfileImages: [(sender: String, path: String?)] {
        peerImages.map { ($0.key, $0.value.loading ? nil : $0.value.path) }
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
        var anyLoading = false
        for person in people where accountId == nil || person.coreId == accountId {
            let known = peerImages[person.coreId]
            guard let json = try? await call("profile_image_status", ["person": .string(person.coreId)]) else {
                // Not reachable now: keep what is shown and try again on a later refresh.
                continue
            }
            guard generation == imageGeneration else { return }
            let status = ProfileImageStatus(json)
            let privateVersion = json["private_revision"].text ?? peerPrivateImageVersions[person.coreId]
            // Without an account there is no picture on the server: it is in their encrypted private profile.
            let guestPicture = status.shownKind == nil && !status.pending && person.anonymous && person.connected
            let shownKind: ProfileImageKind? = guestPicture ? .private : status.shownKind
            let key = shownKind == .private
                ? "private:" + (privateVersion ?? "")
                : status.shownKey
            var entry = known
            let stale = shownKind == .private && privateVersion == nil
                && (known.map { clock().timeIntervalSince($0.at) > Self.peerImageRefetch } ?? false)
            if known == nil || known?.key != key || known?.loading == true || stale {
                var path: String?
                if guestPicture {
                    // Not reachable, or its key comes later with their card: tried again with the next round.
                    guard let bytes = try? await self.openGuestPicture(of: person.coreId) else { continue }
                    path = profileImageStore.add(bytes, name: "peer-\(person.coreId)-private") // i18n-ignore: image cache key
                } else if let kind = status.shownKind,
                   let thumb = try? await client.profileImage(person: person.coreId, kind: kind.rawValue, size: "small") {
                    path = profileImageStore.add(thumb, name: "peer-\(person.coreId)-\(kind.rawValue)")
                }
                // Their newer private picture is on its way, or it didn't download: loading,
                // never their public picture (asked again soon).
                let loading = status.pending || (status.shownKind == .private && path == nil)
                guard generation == imageGeneration else {
                    profileImageStore.remove(path)
                    return
                }
                if path == nil, status.shownKind != nil, known?.key == key, known?.loading != true { continue }
                if let old = known?.path, old != path {
                    profileImageStore.remove(old)
                    dropSizedProfileImages(shown: old)
                }
                entry = PeerProfileImage(key: key, path: path, ai: status.shownAi, at: clock(), kind: shownKind, loading: loading)
                peerImages[person.coreId] = status.shownKind == .public && path == nil ? nil : entry
            }
            guard let entry, let index = people.firstIndex(where: { $0.coreId == person.coreId }) else { continue }
            if entry.loading { anyLoading = true }
            let shownPath = entry.loading ? ProfileImageStore.loadingPath : entry.path
            onPeerProfileImage?(person.coreId, entry.loading ? nil : entry.path)
            let ai = !entry.loading && entry.path != nil && entry.ai
            // The badge belongs to the private photo: only while that photo is what we show.
            let verified = status.shownKind == .private && entry.path != nil ? status.verified : nil
            if people[index].picture != shownPath || people[index].pictureAi != ai || people[index].verified != verified {
                people[index].picture = shownPath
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
        ownMediaSync.peerImageRetry?.cancel()
        ownMediaSync.peerImageRetry = nil
        if anyLoading, accountId == nil {
            ownMediaSync.peerImageRetry = retryLater(ownMediaSync.peerImageAttempt) { $0.refreshPeerImagesLater() }
            ownMediaSync.peerImageAttempt += 1
        } else if !anyLoading {
            ownMediaSync.peerImageAttempt = 0
        }
    }

    /// Sign out: no own or people's pictures stay on this device.
    func forgetProfileImages() {
        imageGeneration += 1
        clearOwnPhotoCache()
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
        ownMediaSync.cancel()
        ownPrivateImagePending = false
        signupPhotoStep = nil
        signupBackgroundStep = false
        signupInterestsStep = false
        signupPeopleStep = false
        forgetBackgrounds()
        verification = nil
    }

    /// The next signup step in `SignupSteps.order`: public picture → private name and face → backgrounds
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
        signupPhotoStep = SignupSteps.photoKind(next)
        signupBackgroundStep = next == .background
        if next == .interests { signupInterestsStep = true }
    }
}
