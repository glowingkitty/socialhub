// The composer's state and actions, apart from the view (PostComposer.swift):
// - attachments are prepared on this device as soon as they're chosen (a "Preparing video… N%"
//   tile while a video is transcoded) and start uploading in the background right away (live);
// - Post waits for preparation, then the uploads, then the public check, with one progress bar;
// - a blocked public post stays in the composer with the category, the reason and the strike
//   sentence; a held one clears with the "waiting for review" note;
// - paused public posting disables "Everyone", a suspension disables the composer;
// - the unfinished post is saved (live) and restored after the app was closed.
// Bare-preview states (`-SHComposerPreview <variant>`, UI tests) match the web's
// PostComposer.preview.ts variants.
//
// Web counterparts: frontend/src/lib/components/PostComposer.tsx, PostComposer.preview.ts,
// frontend/src/lib/post-draft-store.ts, frontend/src/lib/backend/post-uploads.ts
import Foundation
import PhotosUI
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers

/// Something chosen to attach.
enum PostAttachSource: Sendable {
    case picker(PhotosPickerItem)
    case photo(Data)
    /// A video file the app owns until it is prepared: picked with the file importer (chats) or
    /// recorded with the system camera (composer), already copied to a temporary file.
    case videoFile(URL)
    /// UI tests (`-SHTestPostPhoto` / `-SHTestPostVideo`): synthetic media made on the device.
    case testPhoto
    case testVideo

    var isVideo: Bool {
        switch self {
        case .picker(let item):
            let kinds = item.supportedContentTypes
            return !kinds.contains { $0.conforms(to: .image) } && kinds.contains { $0.conforms(to: .movie) }
        case .testVideo, .videoFile: return true
        case .photo, .testPhoto: return false
        }
    }
}

/// Reports a video's progress to the main actor only when the percentage changes.
private final class ProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var last = -1
    private let report: @MainActor @Sendable (Double) -> Void
    init(_ report: @escaping @MainActor @Sendable (Double) -> Void) { self.report = report }
    func callAsFunction(_ share: Double) {
        let percent = ComposerCopy.percent(share)
        let changed = lock.withLock { () -> Bool in
            guard percent != last else { return false }
            last = percent
            return true
        }
        if changed { Task { @MainActor in report(share) } }
    }
}

@MainActor
@Observable
final class PostComposerModel {
    enum Picker { case audience, location, camera }

    /// A tile still being prepared (a video being transcoded).
    struct PreparingTile: Identifiable, Equatable {
        let id: String
        let video: Bool
        var progress: Double
    }

    /// What the saved draft depends on (saved 250 ms after it changes).
    struct DraftKey: Hashable {
        var text: String
        var audience: String
        var choice: PostLocationChoice
        var spot: String
        var media: [String]
    }

    var text = ""
    var audience = "met"
    var choice: PostLocationChoice = .none
    var exactSpot: GeoPoint?
    /// The spot's place name, looked up on this device when it was chosen (AppModel+PostPlaces.swift).
    var spotName = ""
    var media: [PreparedPostMedia] = []
    var preparing: [PreparingTile] = []
    var picker: Picker?
    var publishing = false
    var posting: PostingStage?
    var error = ""
    var blocked: PostModeration?
    var held = false
    var restored = false
    var standing: ModerationStanding?
    /// The plan's posting quota (`post_quota`; demo mode derives one from this device's posts).
    var quota: PostQuota?
    /// Bare previews: offer "Everyone" without the live core, fixed upload states.
    var previewPublic = false
    var previewUploads: [String: MediaUploadState]?
    /// Upload-time AI checks of the preview states (web preview `ai`).
    var previewAi: [String: MediaAiCheck]?
    private(set) var isPreview = false

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var preparations: [String: Task<PreparedPostMedia, Error>] = [:]
    @ObservationIgnored private var processing: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var draftReady = false
    @ObservationIgnored private var activated = false
    /// First composer of this launch: a draft found then is one the person didn't finish.
    private static var firstDraftLoad = true

    // MARK: Derived

    var live: Bool { !isPreview && app?.livePostsActive == true }
    var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var hasDraft: Bool { !trimmed.isEmpty || !media.isEmpty || !preparing.isEmpty }
    var suspended: Bool { standing?.suspended() ?? false }
    var paused: Bool { standing?.publicPaused() ?? false }
    var working: Bool { publishing || !preparing.isEmpty }
    var locked: Bool { publishing || suspended }
    var offersPublic: Bool { previewPublic || (!isPreview && DataMode.live) }
    var restriction: String { ComposerCopy.restriction(standing) }
    var pausedNote: Bool { paused && blocked == nil && (picker == .audience || audience == "public") }
    /// The first quota this draft would go over (checked before sending, web `overQuota`).
    var overQuota: QuotaName? {
        guard let quota else { return nil }
        return QuotaCopy.exceeded(quota, cost: QuotaCopy.cost(audience: audience, media: media, quota: quota))
    }
    var hasVideo: Bool { media.contains(where: \.isVideo) }
    /// Above 2,200 characters (web `overText`): the counter turns into an alert, Post waits.
    var overText: Bool { PostTextLimit.isOver(text) }
    var draftKey: DraftKey {
        DraftKey(text: text, audience: audience, choice: choice,
                 spot: exactSpot.map { "\($0.latitude),\($0.longitude)" } ?? "", media: media.map(\.id))
    }

    var bar: PostingBar? {
        posting.map {
            ComposerCopy.postingBar($0, preparing: preparing.map { PreparingShare(video: $0.video, progress: $0.progress) },
                                    media: media.map(\.isVideo))
        }
    }

    func upload(_ id: String) -> MediaUploadState? {
        previewUploads?[id] ?? (live ? app?.guest.live?.uploads.state(id) : nil)
    }

    // MARK: Setup

    /// The composer appeared: preview state, or (live) the standing and an unfinished draft.
    /// The item's upload-time AI check, shown only while the draft is public (web `aiState`):
    /// the server sees public media anyway; Met and close-friends media never go to the check.
    func ai(_ id: String) -> MediaAiCheck? {
        guard audience == "public" else { return nil }
        return previewAi?[id] ?? (live ? app?.guest.live?.uploads.ai(id) : nil)
    }

    /// Changes when the audience or an item's upload phase changes (web `uploadKey` effect).
    var aiSyncKey: String {
        audience + "|" + media.map { "\($0.id):\(upload($0.id)?.phase.rawValue ?? "")" }.joined(separator: "|")
    }

    /// Start each public draft item's AI check as soon as its upload is complete (in the
    /// background; typing and adding media go on); a Met or close-friends draft forgets them.
    func syncAiChecks() {
        guard live, let uploads = app?.guest.live?.uploads else { return }
        uploads.syncAi(media.map(\.id), publicDraft: audience == "public")
    }

    func connect(_ app: AppModel) {
        guard self.app == nil else { return activate() }
        self.app = app
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-SHUITest"), let index = arguments.firstIndex(of: "-SHComposerPreview"),
           arguments.indices.contains(index + 1) {
            applyPreview(arguments[index + 1], files: app.postDraft.files)
            return
        }
        Task { await loadQuota() }
        activate()
    }

    /// Signed in (now or already): load the standing and restore the unfinished draft, once.
    func activate() {
        guard live, !activated, let app else { return }
        activated = true
        Task { await loadStanding() }
        let announce = Self.firstDraftLoad
        Self.firstDraftLoad = false
        if let draft = app.postDraft.load(), text.isEmpty, media.isEmpty {
            text = draft.text
            audience = draft.audience
            choice = PostLocationChoice(rawValue: draft.locationChoice) ?? .none
            exactSpot = draft.exactSpot
            // A restored spot is named again on this device (the draft keeps only the spot).
            if let spot = draft.exactSpot {
                Task { @MainActor [weak self] in
                    let name = await PostSpotNamer.name(spot)
                    if let self, self.exactSpot == spot { self.spotName = name }
                }
            }
            media = draft.media
            restored = announce
        }
        draftReady = true
        ensureUploads()
    }

    /// Every attachment is uploading or uploaded (restored drafts, a blocked post's media).
    func ensureUploads() {
        guard live, let uploads = app?.guest.live?.uploads else { return }
        for item in media { uploads.add(item) }
    }

    func loadStanding() async {
        guard live, let session = app?.guest.live else { return }
        let standing = try? await session.moderationStatus()
        self.standing = standing ?? nil
    }

    // MARK: Draft

    /// Saves the unfinished post (live only), 250 ms after the last change.
    /// The plan's quota: the live core's, or in demo mode the Free plan counting the posts made on
    /// this device (their ids are UUIDs; the bundled fixtures' are names). Web `loadQuota`.
    @discardableResult
    func loadQuota() async -> PostQuota? {
        guard !isPreview, let app else { return quota }
        if app.livePostsActive {
            guard let session = app.guest.live else { return quota }
            quota = (try? await session.postQuota()) ?? nil
        } else {
            quota = PostQuota.fixture(posts: app.state.posts, meId: app.state.me.id) { UUID(uuidString: $0.id) != nil }
        }
        return quota
    }

    func scheduleSave() {
        guard live, draftReady, let store = app?.postDraft else { return }
        saveTask?.cancel()
        let draft = StoredPostDraft(text: text, audience: audience, locationChoice: choice.rawValue, exactSpot: exactSpot, media: media)
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            try? store.save(draft)
        }
    }

    func reset() {
        for task in preparations.values { task.cancel() }
        preparations = [:]
        text = ""
        media = []
        preparing = []
        picker = nil
        choice = .none
        exactSpot = nil
        spotName = ""
        blocked = nil
        restored = false
        error = ""
    }

    /// Abandon the draft: cancel and delete its uploads, forget the stored copy and its files.
    func discardDraft() {
        let ids = media.map(\.id)
        if live { app?.guest.live?.uploads.discardAll() }
        reset()
        if !isPreview {
            app?.postDraft.forget()
            app?.postDraft.remove(ids)
        }
    }

    // MARK: Attachments

    func attach(_ sources: [PostAttachSource]) {
        guard !sources.isEmpty, preparing.isEmpty, !publishing, !suspended, let app else { return }
        let files = app.postDraft.files
        processing = Task {
            await prepare(sources, files: files)
            processing = nil
        }
    }

    private func prepare(_ sources: [PostAttachSource], files: PostDraftFiles) async {
        error = ""
        held = false
        var errors: [String] = []
        func add(_ message: String) { if !errors.contains(message) { errors.append(message) } }
        for source in sources {
            let video = source.isVideo
            let count = media.count + preparing.count
            if media.contains(where: \.isVideo) || preparing.contains(where: \.video) || (video && count > 0) {
                add(ComposerCopy.selection)
                continue
            }
            if count >= PostMediaLimits.maxImages {
                add(ComposerCopy.tooManyPhotos)
                continue
            }
            let id = UUID().uuidString
            preparing.append(PreparingTile(id: id, video: video, progress: 0))
            let throttle = ProgressThrottle { [weak self] share in self?.setProgress(id, share) }
            let work = Task.detached { try await Self.process(source, id: id, files: files) { throttle($0) } }
            preparations[id] = work
            do {
                let item = try await work.value
                if work.isCancelled {
                    files.remove(item.id)
                } else {
                    media.append(item)
                    if live { app?.guest.live?.uploads.add(item) }
                }
            } catch {
                files.remove(id)
                if !work.isCancelled {
                    add((error as? LocalizedError)?.errorDescription
                        ?? (video ? PostMediaError.unreadableVideo : PostMediaError.unreadableImage).localizedDescription)
                }
            }
            preparations[id] = nil
            preparing.removeAll { $0.id == id }
        }
        error = errors.joined(separator: " ")
    }

    private func setProgress(_ id: String, _ share: Double) {
        guard let index = preparing.firstIndex(where: { $0.id == id }) else { return }
        preparing[index].progress = share
    }

    nonisolated static func process(_ source: PostAttachSource, id: String, files: PostDraftFiles,
                                            progress: @escaping PostMediaProcessing.Progress) async throws -> PreparedPostMedia {
        switch source {
        case .photo(let data):
            return try PostMediaProcessing.photo(data, id: id, files: files)
        case .videoFile(let url):
            defer { try? FileManager.default.removeItem(at: url) }
            return try await PostMediaProcessing.video(url, id: id, files: files, progress: progress)
        case .testPhoto:
            return try PostMediaPreparation.testPhoto(id: id, files: files)
        case .testVideo:
            return try await PostMediaPreparation.testVideo(id: id, files: files, progress: progress)
        case .picker(let item):
            if source.isVideo {
                guard let file = try await item.loadTransferable(type: PickerPostVideo.self) else { throw PostMediaError.unreadableVideo }
                defer { try? FileManager.default.removeItem(at: file.url) }
                return try await PostMediaProcessing.video(file.url, id: id, files: files, progress: progress)
            }
            guard let photo = try await item.loadTransferable(type: PickerPostImage.self) else { throw PostMediaError.unreadableImage }
            try Task.checkCancellation()
            return try PostMediaProcessing.photo(photo.data, id: id, files: files)
        }
    }

    /// The × on a tile still being prepared.
    func stopPreparing(_ id: String) {
        preparations[id]?.cancel()
    }

    func removeMedia(_ id: String) {
        if live { app?.guest.live?.uploads.discard(id) }
        media.removeAll { $0.id == id }
        if !isPreview { app?.postDraft.remove([id]) }
        error = ""
    }

    // MARK: Posting

    /// Press Post (web `publish`). `location` comes from the view (it knows the person's places).
    func publish(location: PostLocation?, locating: Bool, onPublished: @escaping (Bool) -> Void) async {
        guard hasDraft, !overText, !publishing, !locating, !suspended, overQuota == nil, let app else { return }
        if audience == "public" && paused {
            error = ComposerCopy.pausedError(standing)
            return
        }
        if app.guest.active {
            // Posts are shared from an account; the draft stays here meanwhile.
            error = ComposerCopy.guestDraft
            app.guest.signupOpen = true
            return
        }
        publishing = true
        error = ""
        blocked = nil
        held = false
        restored = false
        picker = nil
        let background = app.postingBackground
        let live = self.live
        if live { background.begin() }
        defer {
            publishing = false
            posting = nil
        }
        while let pending = self.processing {
            posting = .preparing
            if let bar { background.report(bar) }
            await pending.value
        }
        let text = trimmed
        let media = self.media
        // Attachments finished preparing meanwhile: check them against the quota too.
        guard error.isEmpty, !text.isEmpty || !media.isEmpty, overQuota == nil else {
            if live { background.finish(shared: false, notify: false) }
            return
        }
        if live {
            do {
                let outcome = try await app.publishLivePost(text: text, audience: audience, location: location, media: media) { [weak self] stage in
                    guard let self else { return }
                    self.posting = stage
                    if let bar = self.bar { background.report(bar) }
                }
                if outcome.blocked {
                    blocked = outcome.moderation ?? PostModeration(reason: outcome.reason)
                    if let strikes = outcome.moderation?.strikes { standing = strikes }
                    background.finish(shared: false)
                    return
                }
                held = outcome.held
            } catch {
                if ComposerCopy.reloadsStanding(error) { Task { await loadStanding() } }
                if let name = QuotaCopy.quotaError(error) {
                    // A plan limit: say which one and when it opens again, from the fresh numbers.
                    let fresh = await loadQuota()
                    self.error = QuotaCopy.limitMessage(name, quota: fresh, hasVideo: hasVideo)
                } else {
                    self.error = ComposerCopy.failure(error)
                }
                background.finish(shared: false)
                return
            }
        } else {
            do {
                _ = try app.publishPost(text: text, audience: audience, location: location, media: media)
            } catch {
                let underlying = error as NSError
                self.error = underlying.domain == NSCocoaErrorDomain && underlying.code == CocoaError.fileWriteOutOfSpace.rawValue
                    ? "This device is out of demo storage. Remove an attachment or reset demo data and try again."
                    : "Couldn’t save this post on this device. Your draft is still here."
                return
            }
        }
        posting = .done
        let wasHeld = held
        reset()
        held = wasHeld
        saveTask?.cancel()
        app.postDraft.forget()
        app.postDraft.remove(media.map(\.id))
        onPublished(!media.isEmpty)
        if live {
            background.finish(shared: true)
            Task { await loadStanding() }
        }
        Task { await loadQuota() }
    }

    // MARK: Previews

    /// A quota for the previews (web PostComposer.preview.ts `quota`): the Free plan with `used`
    /// counts (month, day) per quota; `limits` replaces (month, day) limits (the promo's Plus).
    static func previewQuota(_ used: [QuotaName: (Int, Int)], limits: [QuotaName: (Int, Int)] = [:]) -> PostQuota {
        var quota = PostQuota.fixture(posts: [], meId: "") { _ in false }
        for name in QuotaName.allCases {
            guard var metric = quota.quotas[name] else { continue }
            let (month, day) = used[name] ?? (0, 0)
            let limit = limits[name]
            metric.month = metric.month.map { QuotaPeriod(kind: .month, limit: limit?.0 ?? $0.limit, used: month, resetsAt: $0.resetsAt) }
            metric.day = metric.day.map { QuotaPeriod(kind: .day, limit: limit?.1 ?? $0.limit, used: day, resetsAt: $0.resetsAt) }
            quota.quotas[name] = metric
        }
        return quota
    }

    /// The web's bare-preview variants (PostComposer.preview.ts), for screenshots.

    private func applyPreview(_ name: String, files: PostDraftFiles) {
        isPreview = true
        draftReady = false
        let photoA = try? PostMediaPreparation.stripes(id: "photo-a", colours: [0x2f6f8f, 0xe0a23a, 0x5a8f52, 0xc45a3c], files: files)
        let photoB = try? PostMediaPreparation.stripes(id: "photo-b", colours: [0x7b5ea7, 0xf2c14e, 0x3d9970, 0xe4572e], files: files)
        let photos = [photoA, photoB].compactMap { $0 }
        let day: TimeInterval = 86_400
        func standing(_ count: Int) -> ModerationStanding {
            let strike = ModerationStrike(category: "threat", reason: "It threatens a person.", createdAt: Date(),
                                          expiresAt: Date(timeIntervalSinceNow: 30 * day))
            return ModerationStanding(activeStrikes: count, strikes: Array(repeating: strike, count: count),
                                      publicPostsUntil: count >= 2 ? Date(timeIntervalSinceNow: 7 * day) : nil,
                                      suspendedUntil: count >= 3 ? Date(timeIntervalSinceNow: 30 * day) : nil,
                                      next: count == 1 ? "public_pause" : "suspension")
        }
        func blocked(_ count: Int) {
            text = "I know where you live."
            audience = "public"
            previewPublic = true
            media = Array(photos.prefix(1))
            previewUploads = ["photo-a": MediaUploadState(phase: .uploaded, done: 1, total: 1)]
            self.blocked = PostModeration(outcome: "blocked", category: "threat",
                                          reason: "The post threatens another person with violence.", violation: true,
                                          strikes: standing(count))
            if count >= 2 { self.standing = standing(count) }
        }
        switch name {
        case "uploading":
            text = "Picnic photos from Sunday."
            media = photos
            previewUploads = ["photo-a": MediaUploadState(phase: .uploading, done: 3, total: 8),
                              "photo-b": MediaUploadState(phase: .waiting, done: 0, total: 6)]
        case "preparingVideo":
            text = "The lake at dusk."
            preparing = [PreparingTile(id: "clip", video: true, progress: 0.42)]
        case "posting":
            text = "Picnic photos from Sunday."
            media = photos
            previewUploads = ["photo-a": MediaUploadState(phase: .uploaded, done: 8, total: 8),
                              "photo-b": MediaUploadState(phase: .uploading, done: 2, total: 6)]
            publishing = true
            posting = .uploading(done: 10, total: 14, file: 2, files: 2)
        case "checking":
            text = "Lovely morning at the market."
            audience = "public"
            previewPublic = true
            media = Array(photos.suffix(1))
            previewUploads = ["photo-b": MediaUploadState(phase: .uploaded, done: 6, total: 6)]
            publishing = true
            posting = .checking
        case "blockedWarning": blocked(1)
        case "blockedPaused": blocked(2)
        case "blockedSuspended": blocked(3)
        case "publicPaused":
            text = "Back at the market."
            previewPublic = true
            picker = .audience
            self.standing = standing(2)
        case "suspended":
            self.standing = standing(3)
        case "restored":
            text = "Half-written post about the picnic"
            media = Array(photos.prefix(1))
            restored = true
            previewUploads = ["photo-a": MediaUploadState(phase: .uploading, done: 1, total: 4)]
        case "held":
            previewPublic = true
            audience = "public"
            held = true
        // The quota note near the limit and the limit-reached notes (web PostComposer.preview.ts).
        // Near the limit: 2 public posts left today.
        case "quota":
            text = "Lovely morning at the market."
            audience = "public"
            previewPublic = true
            media = Array(photos.suffix(1))
            previewUploads = ["photo-b": MediaUploadState(phase: .uploaded, done: 6, total: 6)]
            quota = Self.previewQuota([.publicPosts: (12, 8), .publicMedia: (2, 2)])
        case "quotaPrivate":
            text = "Picnic photos from Sunday."
            media = photos
            quota = Self.previewQuota([.privatePosts: (298, 0), .privateMedia: (12, 4)])
        // Plenty left: no note at all (the server enforces the limits in the background).
        case "quotaPlenty":
            text = "Picnic photos from Sunday."
            media = photos
            quota = Self.previewQuota([.privatePosts: (41, 0), .privateMedia: (12, 4)])
        // A video with a full day of photo units: videos have their own allowance, so it can be posted.
        case "quotaVideo":
            text = "The lake at dusk."
            audience = "public"
            previewPublic = true
            if var clip = try? PostMediaPreparation.stripes(id: "clip", colours: [0x1d3557, 0x457b9d, 0xa8dadc, 0xf1faee], files: files) {
                clip.kind = .video
                clip.duration = 42
                media = [clip]
            }
            previewUploads = ["clip": MediaUploadState(phase: .uploaded, done: 9, total: 9)]
            quota = Self.previewQuota([.publicMedia: (5, 5)])
        case "quotaPromo":
            text = "First post!"
            audience = "public"
            previewPublic = true
            var promo = Self.previewQuota([.publicPosts: (1, 1)], limits: [.publicPosts: (300, 20), .publicMedia: (50, 10)])
            promo.plan = "plus"
            promo.promoUntil = Date(timeIntervalSinceNow: 21 * day)
            quota = promo
        // One character short of the counter (UI tests type past 2,000 and past 2,200).
        case "textLimit":
            text = String(repeating: "a", count: PostTextLimit.counterFrom - 1)
        case "quotaReached":
            text = "One more for today."
            audience = "public"
            previewPublic = true
            quota = Self.previewQuota([.publicPosts: (10, 10)])
        // Upload-time AI check of a public draft (owner decision, 29 Nov 2026).
        case "aiChecking", "aiLabelled", "aiPrivate", "aiFailed":
            text = "Market morning."
            audience = name == "aiPrivate" ? "met" : "public"
            previewPublic = true
            media = name == "aiFailed" ? Array(photos.prefix(1)) : photos
            previewUploads = ["photo-a": MediaUploadState(phase: .uploaded, done: 8, total: 8),
                              "photo-b": MediaUploadState(phase: .uploaded, done: 6, total: 6)]
            switch name {
            case "aiChecking": previewAi = ["photo-a": .checking, "photo-b": .checking]
            case "aiLabelled": previewAi = ["photo-a": .done(ai: true), "photo-b": .done(ai: false)]
            // Met and close friends: never checked; a result from a public moment is not shown.
            case "aiPrivate": previewAi = ["photo-a": .done(ai: true)]
            default: previewAi = ["photo-a": .failed]
            }
        case "quotaMediaReached":
            text = "Picnic photos from Sunday."
            audience = "public"
            previewPublic = true
            media = photos
            previewUploads = ["photo-a": MediaUploadState(phase: .uploaded, done: 8, total: 8),
                              "photo-b": MediaUploadState(phase: .uploaded, done: 6, total: 6)]
            quota = Self.previewQuota([.publicMedia: (19, 4)])
        default:
            break
        }
    }
}
