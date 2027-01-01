// The composer's state and actions, apart from the view (PostComposer.swift):
// - attachments are prepared on this device as soon as they're chosen (a "Preparing video… N%"
//   tile while a video is transcoded) and start uploading in the background right away (live);
// - Post waits for preparation, then the uploads, then the public check, with one progress bar;
// - a blocked public post stays in the composer with the category, the reason and what to change:
//   a flagged image is marked "Remove this image" with the reason, flagged text is highlighted
//   with the reason until it changes, and Post waits meanwhile. The SHA-256 hashes of flagged
//   items are kept with the draft, so the same picture attached again is marked at once and never
//   uploaded (docs/specs/posting.md "Strikes"). A held post clears with the "waiting for review" note;
// - no strike information (strikes are private: Settings → Moderation status); paused public
//   posting disables "Everyone" and a suspension disables the composer, each saying when posting
//   works again;
// - a public post that looks like paid promotion asks "Is this a paid partnership or ad?" first
//   (live: `needs_paid_promotion_answer`; demo: Kit `DemoModeration.looksLikePaidPromotion`);
// - the unfinished post is saved (live) and restored after the app was closed;
// - the location comes from the shared place picker (PlacePicker.swift, purpose .post): a nearby
//   venue or search result exactly ("Venue, City"), your own spot or a pin named on this device,
//   just the city (its centre) or the country; it can be changed (the chip) or removed;
// - tapping an attachment opens the post viewer in draft mode; photos can be edited on this
//   device (PhotoEditorView.swift) before processing, upload and the AI check. Each attachment's
//   original stays in memory until the post is sent, so Reset and re-editing never stack edits.
// Bare-preview states (`-SHComposerPreview <variant>`, UI tests) match the web's
// PostComposer.preview.ts variants.
//
// Web counterparts: frontend/src/lib/components/PostComposer.tsx, PostComposer.preview.ts,
// frontend/src/lib/post-draft-store.ts, frontend/src/lib/backend/post-uploads.ts,
// frontend/src/lib/post-location.ts, frontend/src/lib/composer-photo-edit.ts
import Foundation
import PhotosUI
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers

/// Something chosen to attach.
enum PostAttachSource: Sendable {
    case picker(PhotosPickerItem)
    case photo(Data)
    case drawnPhoto(Data, DrawingVectors, filename: String? = nil)
    case rasterSVG(Data, filename: String)
    case document(Data, filename: String)
    /// A video file the app owns until it is prepared: picked with the file importer (chats) or
    /// recorded with the system camera (composer), already copied to a temporary file.
    case videoFile(URL)
    /// UI tests (`-SHTestPostPhoto` / `-SHTestPostVideo`): synthetic media made on the device.
    case testPhoto
    case testVideo

    var drawing: DrawingVectors? {
        if case .drawnPhoto(_, let vectors, _) = self { return vectors }
        return nil
    }

    var filename: String? {
        switch self {
        case .rasterSVG(_, let filename), .document(_, let filename): return filename
        case .drawnPhoto(_, _, let filename): return filename
        default: return nil
        }
    }

    var isVideo: Bool {
        switch self {
        case .picker(let item):
            let kinds = item.supportedContentTypes
            return !kinds.contains { $0.conforms(to: .image) } && kinds.contains { $0.conforms(to: .movie) }
        case .testVideo, .videoFile: return true
        case .photo, .drawnPhoto, .rasterSVG, .document, .testPhoto: return false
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

struct PostPlacePicture: Equatable {
    let path: String
    let key: String
}

@MainActor
@Observable
final class PostComposerModel {
    /// `add` and `event` belong to the refined post box.
    enum Picker: Equatable { case audience, location, camera, audio, project, poll, scheduled, publicAudio, add, event }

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
        var location: PostLocation?
        var place: MeetingPlace?
        var media: [String]
        var flagged: Int
        var audio: PreparedPostMedia?
        var poll: PostPollDefinition?
    }

    var text = ""
    var poll: PostPollDefinition?
    var pollBlocked: Bool { poll.map { audience != "public" || !$0.normalized.complete } ?? false }

    func changePoll(_ definition: PostPollDefinition?) {
        poll = definition
        flaggedText = nil
    }

    var projectReference: ChatMention?
    var pickedMentions: [ChatMention] = []
    private var textWithReferences: String {
        var references = ChatMentions.inText(text, pickedMentions)
        if let projectReference, !references.contains(where: { $0.key == projectReference.key }) {
            references.insert(projectReference, at: 0)
        }
        let links = references.prefix(10).map {
            SharedPostLink.gathering(kind: $0.kind.rawValue, id: $0.id).absoluteString
        }
        return ([trimmed] + links).filter { !$0.isEmpty }.joined(separator: "\n")
    }
    var audience = "met"
    private static let audiencePreference = "post_composer_audience"
    private var defaultAudience = "met"
    private var usesDefaultAudience = true
    @ObservationIgnored private var audienceChange = 0
    @ObservationIgnored private var audienceWrite: Task<Void, Never>?

    private var settingsSession: LiveSession? {
        guard let session = app?.guest.live, session.phase == .signedIn else { return nil }
        return session
    }

    private var audienceKey: String {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-SHUITest") {
            if let index = arguments.firstIndex(of: "-SHPostAudienceTestKey"), arguments.indices.contains(index + 1) {
                return "socialhub.post-composer-audience.test.\(arguments[index + 1])"
            }
            return ""
        }
        let account = settingsSession?.status?.accountId ?? "local"
        return "socialhub.post-composer-audience.\(account)"
    }

    func refreshAudienceDefault() {
        guard !isPreview else { return }
        let key = audienceKey
        guard !key.isEmpty else { return }
        let change = audienceChange
        func apply(_ remembered: String) {
            // Never public in lockdown (docs/specs/lockdown.md LD-21); the remembered choice stays.
            let value = remembered == "public" && app?.lockdownOn == true ? "met" : remembered
            defaultAudience = value
            guard usesDefaultAudience else { return }
            audience = PostAudienceDefault.arriving(value, shown: audience, writing: hasDraft || audio != nil)
        }
        apply(UserDefaults.standard.string(forKey: key) ?? "met")
        guard let session = settingsSession else { return }
        Task { @MainActor in
            guard let preferences = try? await session.loadPreferences(),
                  let value = preferences[Self.audiencePreference].string,
                  ["met", "close", "public"].contains(value),
                  audienceChange == change, audienceKey == key else { return }
            UserDefaults.standard.set(value, forKey: key)
            apply(value)
        }
    }

    func chooseAudience(_ value: String) {
        // The audience sheet closes first (RefinedSheetPhase.duration).
        if value == "public", app?.refusedInLockdown(.post, after: picker == .audience ? .milliseconds(450) : .zero,
                                                     again: { [weak self] in self?.chooseAudience(value) }) == true { return }
        audience = value
        guard !isPreview else { return }
        audienceChange += 1
        usesDefaultAudience = false
        defaultAudience = value
        let key = audienceKey
        if !key.isEmpty { UserDefaults.standard.set(value, forKey: key) }
        guard let session = settingsSession else { return }
        let pending = audienceWrite
        audienceWrite = Task { @MainActor in
            await pending?.value
            guard self.audienceKey == key else { return }
            try? await session.setPreference(Self.audiencePreference, .string(value))
        }
    }

    /// The place picked in the shared place picker (a venue, a spot on the map, or a search result).
    var place: MeetingPlace?
    /// What the post will carry: the picked place exactly (named on this device), only its city,
    /// or only the country. Nothing else about the lookups is kept or sent.
    var location: PostLocation?
    /// "Naming the place…", "Finding the city…" (web PostComposer `locating`); Post waits meanwhile.
    var locating = ""
    var media: [PreparedPostMedia] = []
    var audio: PreparedPostMedia?
    var audioTranscriptionFailed = false

    var mediaForPost: [PreparedPostMedia] { publicAudio && audioChoice == .transcript ? media : mediaWithAudio }
    /// A post for Everyone with its clip on: the first one asks once (docs/specs/posting.md "Audio clips").
    var publicAudio: Bool { audience == "public" && audio != nil }
    /// The account's remembered public audio decision (SocialHubKit PublicAudioChoice).
    var audioChoice: PublicAudioChoice?
    /// Posting waits here for the answer to the public audio notice (nil: cancelled).
    private var audioNoticeAnswer: CheckedContinuation<PublicAudioChoice?, Never>?

    func refreshAudioChoice() {
        guard !isPreview else { return }
        let session = settingsSession
        audioChoice = PublicAudioChoice.local(account: session?.status?.accountId)
        Task { @MainActor in self.audioChoice = await PublicAudioChoice.load(session: session) }
    }

    /// The answer in the public audio sheet: remembered for the account, then posting resumes.
    func answerPublicAudio(_ choice: PublicAudioChoice?) {
        if let choice {
            audioChoice = choice
            if !isPreview { let session = settingsSession; Task { @MainActor in await PublicAudioChoice.save(choice, session: session) } }
        }
        if picker == .publicAudio { picker = nil }
        let answer = audioNoticeAnswer
        audioNoticeAnswer = nil
        answer?.resume(returning: choice)
    }
    /// The editable post body is the source of truth for the recorded speech.
    private func appendTranscript(from clip: PreparedPostMedia?) {
        guard let spoken = clip?.audioTranscript?.text.trimmingCharacters(in: .whitespacesAndNewlines),
              !spoken.isEmpty else { return }
        text = [text, spoken].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private func attachAudio(_ clip: PreparedPostMedia) {
        var attachment = clip
        attachment.audioTranscript = PostAudioTranscript(text: "")
        audio = attachment
    }

    func finishRecording(_ clip: PreparedPostMedia, transcriptionFailed: Bool) {
        removeAudio()
        appendTranscript(from: clip)
        attachAudio(clip)
        audioTranscriptionFailed = transcriptionFailed
        picker = nil
    }

    private func restoreAudio(_ clip: PreparedPostMedia?, includeAudio: Bool?) {
        // Older drafts kept their transcript inside the attachment and could exclude the clip.
        appendTranscript(from: clip)
        audio = nil
        audioTranscriptionFailed = false
        if let clip, includeAudio != false { attachAudio(clip) }
    }

    func removeAudio() {
        guard let id = audio?.id else { return }
        app?.guest.live?.uploads.discard(id)
        app?.postDraft.remove([id])
        audio = nil
        audioTranscriptionFailed = false
    }
    /// The attachment open in the viewer (draft mode) and the photo open in the editor.
    var viewing: Int?
    var editing: String?
    /// Ids whose photo edits are being applied.
    var applying: [String] = []
    var preparing: [PreparingTile] = []
    var picker: Picker?
    /// UI tests only: what opened and closed the pickers (shown as the composer's accessibility value).
    var closeTrace: [String] = []
    static let uiTest = ProcessInfo.processInfo.arguments.contains("-SHUITest")
    var publishing = false
    /// Publishing with a time: the bar, Post and the background task say "Scheduling".
    var scheduling = false
    var posting: PostingStage?
    var error = ""
    var blocked: PostModeration?
    /// The rejected post's id (its statement of reasons can be appealed).
    var blockedId = ""
    /// "Is this a paid partnership or ad?" after Post: the waiting post's id ("" in the demo, where
    /// nothing was sent yet).
    var paidQuestion: String?
    private var paidScheduleTargets: [String]?
    private var paidScheduleAt: Date?
    var answeringPaid = false
    var held = false
    /// Refined post box: the time set for this post; Post then reads "Schedule".
    var scheduleAt: Date?
    /// Refined post box: the picture of the chosen event or space, on the place button.
    var placePicture: PostPlacePicture?
    var restored = false
    /// Items the check flagged in this draft, by content hash: never sent again.
    var flagged: [FlaggedMedia] = []
    /// The flagged text and why (highlighted until it changes).
    var flaggedText: FlaggedText?
    /// Each attachment's content hashes (prepared file and chosen original), once known.
    var hashes: [String: [String]] = [:]
    /// Bare previews: what pressing Post answers (instead of the demo's local post).
    var previewPublish: PublishOutcome?
    var standing: ModerationStanding?
    /// The plan's posting quota (`post_quota`; demo mode derives one from this device's posts).
    var quota: PostQuota?
    /// Bare previews: offer "Everyone" without the live core, fixed upload states.
    var previewPublic = false
    var previewUploads: [String: MediaUploadState]?
    /// Upload-time AI checks of the preview states (web preview `ai`).
    var previewAi: [String: MediaAiCheck]?
    /// Bare previews: a Buffer connection for "Also post to…" (no core calls).
    var previewBuffer: BufferConnection?
    private(set) var isPreview = false
    /// "Also post to…" through Buffer (docs/specs/crossposting.md): the channels for this public post
    /// (nil: the account's defaults), the mode (nil: the account's), and what each platform would
    /// refuse (the core's `crosspost_check`).
    var cross: [String]?
    var crossProblems: [String: [CrosspostProblem]] = [:]

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var preparations: [String: Task<(PreparedPostMedia, Data?, [String], GeoPoint?), Error>] = [:]
    @ObservationIgnored private var processing: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// Several drafts (docs/specs/posting.md "Drafts"): the stored draft open here and its revision.
    var draftId: String?
    var draftRevision = 0
    var draftsOpen = false
    /// Saves of the open draft run one after another; the next one waits 1.2 s after a change.
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var storeTask: Task<Void, Never>?
    @ObservationIgnored private var localDrafts: LocalPostDrafts?
    @ObservationIgnored private var draftReady = false
    @ObservationIgnored private var usesShareReference = false
    /// Each attachment's original photo and saved edit, kept in memory until the post is sent.
    @ObservationIgnored private var originals: [String: PhotoEditOrigin] = [:]
    private var photoPositions: [String: GeoPoint] = [:]
    var photoPosition: GeoPoint? { media.lazy.compactMap { self.photoPositions[$0.id] }.first }
    @ObservationIgnored private var edits: [String: Task<Void, Never>] = [:]
    /// Bumped by every location change, so a slower lookup never overwrites a newer choice.
    @ObservationIgnored private var locationRequest = 0
    @ObservationIgnored private var activated = false
    /// First composer of this launch: a draft found then is one the person didn't finish.
    private static var firstDraftLoad = true

    // MARK: Derived

    /// Where this composer's drafts live: an account's are end-to-end encrypted and synced through
    /// the core; the demo and guests keep theirs on this device (web `draftsApi`).
    var draftsStore: (any PostDraftsStore)? {
        guard !isPreview, !usesShareReference, let app else { return nil }
        if live, !app.guest.active, let session = app.guest.live, session.isSignedIn { return session.drafts }
        if let localDrafts, localDrafts.store == app.postDraft { return localDrafts }
        let local = LocalPostDrafts(store: app.postDraft)
        localDrafts = local
        return local
    }
    var draftsSynced: Bool { draftsStore?.synced == true }
    /// Attachments are being prepared or (synced) still uploading: switching drafts waits.
    var draftsBusy: Bool {
        working || (draftsSynced && mediaWithAudio.contains { app?.guest.live?.uploads.handle($0.id) == nil })
    }
    private var mediaWithAudio: [PreparedPostMedia] { media + (audio.map { [$0] } ?? []) }

    var live: Bool { !isPreview && app?.livePostsActive == true }
    var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var hasDraft: Bool { audio != nil || !trimmed.isEmpty || !media.isEmpty || !preparing.isEmpty || projectReference != nil || poll != nil }
    var suspended: Bool { standing?.suspended() ?? false }
    var paused: Bool { standing?.publicPaused() ?? false }
    /// Public posts wait for one connection in person (docs/specs/posting.md).
    var needsMeeting: Bool { !suspended && !paused && quota?.needsMeeting == true }
    var publicBlocked: Bool { paused || needsMeeting }
    /// Why public is not available now: the bold line and the details.
    var publicBlockedCopy: (title: String, detail: String) {
        paused ? (ComposerCopy.pausedFirst(standing), ComposerCopy.pausedSecond) : (ComposerCopy.needsMeeting, ComposerCopy.needsMeetingDetails)
    }
    var working: Bool { publishing || !preparing.isEmpty }
    var locked: Bool { publishing || suspended }
    var offersPublic: Bool { poll != nil || previewPublic || (!isPreview && DataMode.live) }
    var restriction: String { ComposerCopy.restriction(standing) }
    /// The account's Buffer connection when it can be used here (signed in, live; or a preview).
    var crossConnection: BufferConnection? {
        if let previewBuffer { return previewBuffer }
        guard !isPreview, app?.bufferSession != nil, let buffer = app?.buffer, buffer.connected else { return nil }
        return buffer
    }
    /// Channels "Also post to…" offers; empty hides the button (web `crossOn`).
    var crossChannels: [BufferChannel] { poll == nil ? crossConnection?.choosable ?? [] : [] }
    var crossPublic: Bool { audience == "public" && poll == nil }
    var crossSelected: [String] {
        (cross ?? pendingCrossDefaults ?? crossConnection?.defaults ?? []).filter { id in crossChannels.contains { $0.id == id } }
    }
    var crossModeValue: CrosspostMode { crossConnection?.mode ?? .now }
    /// Chosen channels the platforms would accept (a blocking problem skips one).
    var crossTargets: [String] {
        Crosspost.targets(crossSelected, problems: crossProblems).filter { id in
            crossModeValue != .queue || !crossChannels.contains { $0.id == id && Crosspost.isDirect($0.service) }
        }
    }
    var crossTextIssue: CrosspostProblem? {
        crossPublic ? Crosspost.textIssue(crossSelected, problems: crossProblems) : nil
    }
    var crossNotes: [String] {
        Crosspost.attachmentNotes(channels: crossChannels, selected: crossSelected, problems: crossProblems, media: media)
    }
    /// Changes when the check has to run again (debounced in the view).
    var crossCheckKey: String {
        guard crossPublic, !crossSelected.isEmpty else { return "" }
        return crossModeValue.rawValue + "|" + crossSelected.joined(separator: ",") + "|" + trimmed + "|" + media.map(\.id).joined(separator: ",")
    }
    var pausedNote: Bool { publicBlocked && blocked == nil && (picker == .audience || audience == "public") }
    /// The first quota this draft would go over (checked before sending, web `overQuota`).
    var overQuota: QuotaName? {
        guard let quota else { return nil }
        return QuotaCopy.exceeded(quota, cost: QuotaCopy.cost(audience: audience, media: mediaForPost, quota: quota))
    }
    var hasVideo: Bool { media.contains(where: \.isVideo) }
    /// Above 2,200 characters (web `overText`): the counter turns into an alert, Post waits.
    var overText: Bool { PostTextLimit.isOver(text) }
    var draftKey: DraftKey {
        DraftKey(text: text, audience: audience, location: location, place: place, media: media.map(\.id), flagged: flagged.count, audio: audio, poll: poll)
    }

    /// The flag of an attachment: flagged as this id, or the same bytes as a flagged item.
    func flag(of id: String) -> FlaggedMedia? {
        ComposerFlags.flag(of: id, hashes: hashes[id] ?? [], in: flagged)
    }
    /// Known and not flagged: only such an item is uploaded or checked (a flagged one is never sent).
    func sendable(_ id: String) -> Bool { hashes[id] != nil && flag(of: id) == nil }
    /// The flagged attachments in this draft.
    var flaggedItems: [FlaggedMedia] { media.compactMap { flag(of: $0.id) } }
    /// The flagged text is unchanged (Post waits).
    var textFlagged: Bool { ComposerFlags.textFlagged(flaggedText, text: text) }
    /// Something flagged is still here: Post waits.
    var hasFlags: Bool { textFlagged || !flaggedItems.isEmpty }

    var bar: PostingBar? {
        posting.map {
            ComposerCopy.postingBar($0, preparing: preparing.map { PreparingShare(video: $0.video, progress: $0.progress) },
                                    media: media.map(\.isVideo), scheduling: scheduling)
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
        if let preview = previewAi?[id] { return preview }
        // The item's own AI declaration (C2PA/IPTC) shows at once and needs no check
        // (docs/specs/posting.md "At Post, never while drafting").
        if media.contains(where: { $0.id == id && $0.aiProvenance != nil }) { return .done(ai: true) }
        return live ? app?.guest.live?.uploads.ai(id) : nil
    }

    /// Changes when the audience or an item's upload phase changes (web `uploadKey` effect).
    var aiSyncKey: String {
        audience + "|" + media.map { "\($0.id):\(upload($0.id)?.phase.rawValue ?? ""):\(sendable($0.id))" }.joined(separator: "|") // i18n-ignore: debug key
    }

    /// No AI or moderation check while drafting (owner, 19 Dec 2026; web PostComposer.tsx): a
    /// picture is checked only once Post is pressed with Everyone (`ready(publicDraft: true)`), so
    /// a draft switched to Met or close friends first has sent nothing. A Met or close-friends
    /// draft forgets a result from an earlier public attempt; a flagged item is never checked.
    func syncAiChecks() {
        guard live, let uploads = app?.guest.live?.uploads else { return }
        uploads.draftAudienceChanged(media.filter { sendable($0.id) }.map(\.id), publicDraft: audience == "public")
        uploads.draftAudienceChanged(media.filter { !sendable($0.id) }.map(\.id), publicDraft: false)
    }

    /// Shared into SocialHub (Features/Share): adds the text (after any unfinished draft text) and
    /// the media; waits for `connect` when the composer isn't on screen yet.
    @ObservationIgnored private var pendingShared: SharedPostDraft?

    func startShared(_ shared: SharedPostDraft) {
        guard app != nil else {
            pendingShared = shared
            return
        }
        let current = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = current.isEmpty ? shared.text : current + "\n\n" + shared.text
        if !shared.sources.isEmpty { attach(shared.sources) }
    }

    func connect(_ app: AppModel, shareReference: String? = nil) {
        guard self.app == nil else { return activate() }
        self.app = app
        defer {
            if let shared = pendingShared {
                pendingShared = nil
                startShared(shared)
            }
        }
        usesShareReference = shareReference != nil
        if let shareReference { text = shareReference }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-SHUITest"), let index = arguments.firstIndex(of: "-SHComposerPreview"),
           arguments.indices.contains(index + 1) {
            applyPreview(arguments[index + 1], files: app.postDraft.files)
            closeTrace.append("preview \(picker.map { "\($0)" } ?? "none")") // i18n-ignore: debug key
            return
        }
        refreshAudienceDefault()
        refreshAudioChoice()
        Task { await loadQuota() }
        // The demo keeps its strikes on this device; accounts load theirs in `activate`.
        if !live { Task { await loadStanding() } }
        activate()
    }

    /// Signed in (now or already): load the standing and restore the unfinished draft, once.
    func activate() {
        guard (live || !DataMode.live), !activated, let app else { return }
        activated = true
        if live { Task { await loadStanding() } }
        guard !usesShareReference else { return }
        let announce = Self.firstDraftLoad
        Self.firstDraftLoad = false
        guard draftsSynced, let store = draftsStore else {
            if let draft = app.postDraft.load(), text.isEmpty, media.isEmpty, audio == nil, poll == nil {
                apply(draft)
                restored = announce
            }
            draftReady = true
            ensureUploads()
            return
        }
        // Synced drafts: the copy on this device unless another device changed or finished it.
        Task { @MainActor [weak self] in
            let listed = try? await store.list()
            guard let self else { return }
            if let draft = app.postDraft.load(), self.text.isEmpty, self.media.isEmpty, self.audio == nil, self.poll == nil {
                let found = draft.draftId.flatMap { id in listed?.first { $0.id == id } }
                if listed != nil, draft.draftId != nil, found == nil {
                    // Posted or deleted on another device meanwhile: that draft is done.
                    app.postDraft.forget()
                } else if let found, found.revision > (draft.revision ?? 0) {
                    do { try await self.openStored(found.id) } catch { self.apply(draft) }
                    self.restored = announce
                } else {
                    self.apply(draft)
                    self.restored = announce
                }
            }
            self.draftReady = true
            self.ensureUploads()
            // Changes made while the drafts were loading are saved now.
            self.scheduleSave()
            self.scheduleStore()
        }
    }

    /// Show this device's copy of the open draft.
    private func apply(_ draft: StoredPostDraft) {
        guard let app else { return }
        text = draft.text
        audience = draft.audience
        usesDefaultAudience = false
        let saved = draft.restoredLocation(me: app.state.me, grouper: app.grouper)
        location = saved.location
        place = saved.place
        if saved.needsName, let spot = saved.location {
            // A draft from before the place picker: its spot named again on this device.
            Task { @MainActor [weak self] in
                let name = await PostSpotNamer.name(spot.point)
                if let self, self.location == spot { self.location?.label = PostPlacePick.clip(name) }
            }
        }
        media = draft.media.filter { !$0.isAudio }
        restoreAudio(draft.media.first(where: \.isAudio), includeAudio: draft.includeAudio)
        poll = draft.poll
        flagged = draft.flagged ?? []
        draftId = draft.draftId
        draftRevision = draft.revision ?? 0
    }

    /// Show a stored draft from the list.
    private func apply(_ draft: PostDraftContent, id: String, revision: Int) {
        text = draft.text
        audience = draft.audience
        usesDefaultAudience = false
        location = draft.location
        place = draft.place
        media = draft.media.filter { !$0.isAudio }
        restoreAudio(draft.media.first(where: \.isAudio), includeAudio: draft.includeAudio)
        poll = draft.poll
        flagged = draft.flagged ?? []
        draftId = id
        draftRevision = revision
    }

    private func openStored(_ id: String) async throws {
        guard let store = draftsStore else { return }
        let opened = try await store.open(id)
        apply(opened.draft, id: opened.id, revision: opened.revision)
        ensureUploads()
    }

    /// Changes when the stored draft has to follow (synced: once each attachment has finished uploading).
    var storeKey: String {
        "\(draftKey.hashValue)|" + mediaWithAudio.map { "\(upload($0.id)?.phase.rawValue ?? ""):\(app?.guest.live?.uploads.handle($0.id) ?? "")" }.joined(separator: ",") // i18n-ignore: debug key
    }

    func scheduleStore() {
        guard !isPreview, !usesShareReference, draftReady, draftsStore != nil else { return }
        storeTask?.cancel()
        storeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            self?.storeDraft()
        }
    }

    private var draftContent: PostDraftContent {
        PostDraftContent(text: text, audience: audience, location: location, place: place, poll: poll,
                         flagged: flagged, media: mediaWithAudio)
    }

    /// Save the open draft (one save at a time; web `storeDraft`). An empty composer removes its
    /// draft. Another device's change or deletion keeps this version as a new draft; media whose
    /// stored copies are gone are left out and removed here too.
    @discardableResult
    func storeDraft() -> Task<Void, Never> {
        let previous = saving
        let run = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, let store = self.draftsStore, !self.publishing else { return }
            let content = self.draftContent
            if content.isEmpty && self.audio == nil {
                let gone = self.draftId
                self.draftId = nil
                self.draftRevision = 0
                if let gone { try? await store.remove(gone) }
                return
            }
            let startedWith = self.draftId
            guard let result = try? await store.save(startedWith, revision: self.draftRevision, content),
                  self.draftId == startedWith else { return }
            self.draftId = result.id
            self.draftRevision = result.revision
            if result.forked { self.app?.notify(L10n.Composer.draftForked) }
            if result.dropped > 0 {
                let gone = Set(result.droppedIds)
                self.media.removeAll { gone.contains($0.id) }
                if let clip = self.audio, gone.contains(clip.id) { self.audio = nil }
                for id in gone { self.app?.guest.live?.uploads.forget(id) }
                self.app?.notify(L10n.Composer.draftMediaDropped(count: result.dropped))
            }
            self.scheduleSave()
        }
        saving = run
        return run
    }

    /// Leave the open draft (it stays stored) and let its uploads belong to it ("New draft").
    func leaveDraft() async {
        storeTask?.cancel()
        await storeDraft().value
        if draftsSynced, let uploads = app?.guest.live?.uploads {
            for item in mediaWithAudio { uploads.forget(item.id) }
        }
        reset()
        app?.postDraft.forget()
    }

    func openDraft(_ id: String) async throws {
        await leaveDraft()
        try await openStored(id)
        restored = false
    }

    func deleteDraft(_ id: String) async throws {
        if id == draftId {
            discardDraft()
            await saving?.value
        } else {
            try await draftsStore?.remove(id)
        }
    }

    /// Every attachment that isn't flagged is uploading or uploaded (restored drafts, a blocked
    /// post's media). Attachments whose hashes aren't known yet (a restored draft) are hashed first.
    func ensureUploads() {
        let unknown = media.filter { hashes[$0.id] == nil }
        if !unknown.isEmpty, let files = app?.postDraft.files {
            Task { @MainActor [weak self] in
                for item in unknown {
                    let found = await Task.detached { Self.hashPrepared(item, files: files) }.value
                    guard let self, self.media.contains(where: { $0.id == item.id }), self.hashes[item.id] == nil else { continue }
                    self.hashes[item.id] = found
                }
                self?.startUploads()
            }
        }
        startUploads()
    }

    private func startUploads() {
        guard live, let uploads = app?.guest.live?.uploads else { return }
        for item in media where sendable(item.id) { uploads.add(item) }
    }

    /// The content hashes of a prepared attachment (its full file), for a draft restored or
    /// edited after its original is gone.
    nonisolated static func hashPrepared(_ item: PreparedPostMedia, files: PostDraftFiles) -> [String] {
        [ContentHash.hex(fileAt: files.url(item, .full))].compactMap { $0 }
    }

    /// The account's strikes and restrictions; the demo's are kept on this device (Kit
    /// `DemoModerationStore`, web demo-moderation.ts).
    func loadStanding() async {
        guard !isPreview, let app else { return }
        if app.livePostsActive && app.guest.live == nil { return }
        standing = await app.moderationStanding()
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
        guard !isPreview, !usesShareReference, draftReady, let store = app?.postDraft else { return }
        saveTask?.cancel()
        var draft = StoredPostDraft(text: text, audience: audience, location: location, place: place, media: media + (audio.map { [$0] } ?? []), flagged: flagged, poll: poll)
        draft.draftId = draftId
        draft.revision = draftId == nil ? nil : draftRevision
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            try? store.save(draft)
        }
    }

    func reset() {
        for task in preparations.values { task.cancel() }
        preparations = [:]
        for task in edits.values { task.cancel() }
        edits = [:]
        if !isPreview {
            usesDefaultAudience = true
            audience = defaultAudience
        }
        text = ""
        projectReference = nil
        pickedMentions = []
        media = []
        audio = nil
        poll = nil
        audioTranscriptionFailed = false
        originals = [:]
        photoPositions = [:]
        applying = []
        viewing = nil
        editing = nil
        preparing = []
        if picker != nil { closeTrace.append("reset") }
        picker = nil
        locationRequest += 1
        place = nil
        location = nil
        locating = ""
        blocked = nil
        blockedId = ""
        flagged = []
        flaggedText = nil
        hashes = [:]
        paidQuestion = nil
        paidScheduleTargets = nil
        paidScheduleAt = nil
        scheduleAt = nil
        placePicture = nil
        restored = false
        error = ""
        draftId = nil
        draftRevision = 0
    }

    /// Abandon the draft: cancel and delete its uploads, forget the stored copy and its files.
    /// The stored draft goes first, so its media are no longer kept for it (web `discardDraft`).
    func discardDraft() {
        let ids = media.map(\.id) + (audio.map { [$0.id] } ?? [])
        let stored = draftId
        let store = draftsStore
        let uploads = live ? app?.guest.live?.uploads : nil
        let preview = isPreview
        storeTask?.cancel()
        let pending = saving
        reset()
        if !preview && !usesShareReference { app?.postDraft.forget() }
        saving = Task { @MainActor [weak self] in
            await pending?.value
            if let stored, let store { try? await store.remove(stored) }
            if let uploads { for id in ids { uploads.discard(id) } }
            if !preview { self?.app?.postDraft.remove(ids) }
        }
    }

    // MARK: Attachments

    func attach(_ sources: [PostAttachSource], fromCamera: Bool = false) {
        guard !sources.isEmpty, preparing.isEmpty, !publishing, !suspended, let app else { return }
        let files = app.postDraft.files
        processing = Task {
            await prepare(sources, files: files, fromCamera: fromCamera)
            processing = nil
        }
    }

    private func prepare(_ sources: [PostAttachSource], files: PostDraftFiles, fromCamera: Bool) async {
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
            let work = Task.detached { try await Self.processKeepingOriginal(source, id: id, files: files) { throttle($0) } }
            preparations[id] = work
            do {
                let (captured, original, found, gps) = try await work.value
                var item = captured
                item.fromCamera = fromCamera
                if work.isCancelled {
                    files.remove(item.id)
                } else {
                    // Known content hashes first: an item the check flagged in this draft is
                    // marked at once and never uploaded.
                    hashes[item.id] = found
                    photoPositions[item.id] = gps
                    media.append(item)
                    if let original { originals[item.id] = PhotoEditOrigin(source: original, baseDrawing: item.drawing) }
                    if live && sendable(item.id) { app?.guest.live?.uploads.add(item) }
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

    /// `process`, keeping a photo's original bytes for editing (web `originals`), with the content
    /// hashes of the prepared file and of the chosen original (web `hashItem`): how an item the
    /// check flagged is recognised when it is attached again.
    nonisolated static func processKeepingOriginal(_ source: PostAttachSource, id: String, files: PostDraftFiles,
                                                   progress: @escaping PostMediaProcessing.Progress) async throws -> (PreparedPostMedia, Data?, [String], GeoPoint?) {
        var prepared: PreparedPostMedia
        var provenance: AiProvenance?
        var original: Data?
        var sourceHash: String?
        var gps: GeoPoint?
        switch source {
        case .photo(let data), .rasterSVG(let data, _):
            provenance = MediaProvenance.image(data)
            gps = PostMediaProcessing.photoGPS(data)
            prepared = try PostMediaProcessing.photo(data, id: id, files: files)
            original = data
        case .drawnPhoto(let data, _, _):
            provenance = MediaProvenance.image(data)
            prepared = try await process(source, id: id, files: files, progress: progress)
            original = data
        case .picker(let item) where !source.isVideo:
            guard let photo = try await item.loadTransferable(type: PickerPostImage.self) else { throw PostMediaError.unreadableImage }
            try Task.checkCancellation()
            provenance = MediaProvenance.image(photo.data)
            let data = try await rasterPickerImage(photo.data, item: item)
            gps = PostMediaProcessing.photoGPS(data)
            prepared = try PostMediaProcessing.photo(data, id: id, files: files)
            original = data
        case .picker(let item):
            guard let file = try await item.loadTransferable(type: PickerPostVideo.self) else { throw PostMediaError.unreadableVideo }
            defer { try? FileManager.default.removeItem(at: file.url) }
            provenance = MediaProvenance.video(file.url)
            sourceHash = ContentHash.hex(fileAt: file.url)
            prepared = try await PostMediaProcessing.video(file.url, id: id, files: files, progress: progress)
        case .document(let data, _):
            sourceHash = ContentHash.hex(data)
            prepared = try await process(source, id: id, files: files, progress: progress)
        case .videoFile(let url):
            provenance = MediaProvenance.video(url)
            sourceHash = ContentHash.hex(fileAt: url)
            prepared = try await process(source, id: id, files: files, progress: progress)
        default:
            prepared = try await process(source, id: id, files: files, progress: progress)
        }
        prepared.aiProvenance = provenance
        var found = hashPrepared(prepared, files: files)
        if let hash = original.map({ ContentHash.hex($0) }) ?? sourceHash, !found.contains(hash) { found.append(hash) }
        return (prepared, original, found, gps)
    }

    nonisolated static func process(_ source: PostAttachSource, id: String, files: PostDraftFiles,
                                            progress: @escaping PostMediaProcessing.Progress) async throws -> PreparedPostMedia {
        switch source {
        case .photo(let data), .rasterSVG(let data, _):
            return try PostMediaProcessing.photo(data, id: id, files: files)
        case .drawnPhoto(let data, let vectors, _):
            var prepared = try PostMediaProcessing.photo(data, id: id, files: files)
            prepared.drawing = vectors
            return prepared
        case .document(let bytes, let filename):
            return try await DocumentAttachment.preparePost(bytes, filename: filename, id: id, files: files)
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
            let data = try await rasterPickerImage(photo.data, item: item)
            return try PostMediaProcessing.photo(data, id: id, files: files)
        }
    }

    nonisolated static func rasterPickerImage(_ data: Data, item: PhotosPickerItem) async throws -> Data {
        guard item.supportedContentTypes.contains(.svg) else { return data }
        return try await DocumentAttachment.rasterSVG(data)
    }

    /// The × on a tile still being prepared.
    func stopPreparing(_ id: String) {
        preparations[id]?.cancel()
    }

    func removeMedia(_ id: String) {
        if live { app?.guest.live?.uploads.discard(id) }
        edits[id]?.cancel()
        edits[id] = nil
        originals[id] = nil
        photoPositions[id] = nil
        hashes[id] = nil
        media.removeAll { $0.id == id }
        if !isPreview { app?.postDraft.remove([id]) }
        error = ""
    }

    // MARK: Location

    /// The profile's city and country (web `locationChoices`), no lookup for either.
    private var profileCity: PostLocationOption? { app.flatMap { PostLocations.city(for: $0.state.me, grouper: $0.grouper) } }
    var pickedSpot: Bool { PostPlacePick.hasSpot(place) }
    /// "Just the city · Berlin": the picked place's city, else (without a spot) the profile's.
    var cityName: String? { PostPlacePick.cityName(place: place, profileCity: profileCity?.label) }
    var country: PostLocation? { PostPlacePick.country(place: place, profileCountry: app.flatMap { PostLocations.country(for: $0.state.me)?.label }) }
    /// Where the map opens without your position: the profile's city.
    var placeFallback: GeoPoint? { profileCity?.point }

    /// A place from the shared picker: a venue or a search result is posted exactly with its name;
    /// your own spot or a pin set on the map is named on this device first (web `choosePlace`).
    func choosePlace(_ next: MeetingPlace?) {
        locationRequest += 1
        let request = locationRequest
        place = next
        locating = ""
        error = ""
        switch PostPlacePick.pick(next) {
        case .none:
            location = nil
        case .exact(let exact):
            // A typed name without a spot has no post location until a suggestion or the map gives one.
            location = exact
            if let next, exact != nil, next.city == nil { findCity(next) }
        case .nameOnDevice(let spot):
            locating = PostPlaces.naming
            Task { @MainActor [weak self] in
                let name = await PostSpotNamer.name(spot)
                guard let self, request == self.locationRequest, let current = self.place else { return }
                self.locating = ""
                self.location = PostPlacePick.exactLocation(current, label: name)
            }
        }
    }

    /// A venue without a city (common for map places) gets one from a reverse lookup, so "Just the
    /// city" can name it. The post's label stays the venue's name.
    private func findCity(_ picked: MeetingPlace) {
        guard let point = picked.point else { return }
        Task { @MainActor [weak self] in
            let found = await PlaceLookup.city(at: point)
            guard let self, self.place == picked, let filled = PostPlacePick.withCity(picked, found: found) else { return }
            self.place = filled
        }
    }

    /// Only the city: the city's centre, never the picked spot (web `chooseCity`).
    func chooseCity() async {
        locationRequest += 1
        let request = locationRequest
        error = ""
        var label = cityName
        if label == nil, let picked = place, let point = picked.point {
            // The venue came without a city: one reverse lookup, as the contact form does.
            locating = PostPlacePick.findingCity
            let found = await PlaceLookup.city(at: point)
            guard request == locationRequest else { return }
            if let filled = PostPlacePick.withCity(picked, found: found) {
                label = filled.city
                place = filled
            }
        }
        var centre: GeoPoint?
        if let label {
            centre = app?.grouper.knownCity(label)
            if centre == nil { centre = (try? await PlaceLookup.cities(label))?.first?.point }
        }
        guard request == locationRequest else { return }
        locating = ""
        guard let label, let centre else {
            error = PostPlacePick.cityNotFound
            return
        }
        location = PostPlacePick.cityLocation(label, centre: centre)
        picker = nil
    }

    func chooseCountry(_ choice: PostLocation) {
        locationRequest += 1
        locating = ""
        error = ""
        location = choice
        picker = nil
    }

    func removeLocation() {
        locationRequest += 1
        place = nil
        placePicture = nil
        location = nil
        locating = ""
        picker = nil
    }

    /// One tap in the shared place picker (web `pickPlace`). An event or space without a public spot
    /// is linked instead.
    func pickPlace(_ choice: PlaceChoice, picture: PostPlacePicture?) {
        placePicture = picture
        switch choice {
        case .country(let only):
            if let spot = PostPlacePick.countryLocation(only.name) { chooseCountry(spot) }
        case .city(let city):
            pickCity(city)
        case .place(let spot):
            choosePlace(spot)
        case .event(let mention, let venue, let isPublic), .space(let mention, let venue, let isPublic):
            guard var spot = venue, spot.point != nil else {
                placePicture = nil
                projectReference = mention
                return
            }
            // A private event's name stays out of the post: only its venue shows.
            if isPublic { spot.name = mention.name }
            choosePlace(spot)
        }
    }

    private func pickCity(_ city: MeetingPlace) {
        // The country stays that of the picked place, not the profile's.
        if place?.city != city.name { place = nil }
        guard let centre = city.point else {
            Task { await chooseCity() }
            return
        }
        locationRequest += 1
        locating = ""
        error = ""
        location = PostPlacePick.cityLocation(city.name, centre: centre)
    }

    /// Where the text gets too long, for the post itself or a chosen network (UTF-16 offset).
    var overflowStart: Int? {
        let own = PostTextLimit.overflowStart(text)
        guard crossPublic, let other = TextOverflow.of(channels: crossChannels, selected: crossSelected, problems: crossProblems) else { return own }
        // The networks get the text without the spaces around it.
        let lead = text.prefix { $0.isWhitespace }.utf16.count
        return min(own ?? .max, other.from + lead)
    }

    // MARK: Photo edits

    /// The original photo and saved edit of an attachment (a restored draft: its prepared copy).
    func origin(for id: String) -> PhotoEditOrigin? {
        if let kept = originals[id] { return kept }
        guard let item = media.first(where: { $0.id == id }), item.kind == .image,
              let data = try? app?.postDraft.files.data(item, .full) else { return nil }
        // Read once: editing starts from the prepared copy, and there is nothing older to reset to.
        let origin = PhotoEditOrigin(source: data, edit: nil, kept: false, baseDrawing: item.drawing)
        originals[id] = origin
        return origin
    }

    /// The attachment an edit makes (or the original again), prepared and uploaded like a new one
    /// (web `editMedia`): new id, the old upload discarded, the AI check on the edited result.
    func editMedia(_ id: String, edit: PhotoEdit?) {
        guard let app, let original = origin(for: id), original.needsWork(edit) else { return }
        let next = PhotoEdit.isOriginal(edit) ? nil : edit
        let base = original.baseDrawing
        let files = app.postDraft.files
        let newID = UUID().uuidString
        applying.append(id)
        let provenance = media.first(where: { $0.id == id })?.aiProvenance
        let work = Task.detached { () throws -> (PreparedPostMedia, [String]) in
            var prepared = try PhotoEditRenderer.prepare(original.source, edit: next, id: newID, files: files)
            prepared.aiProvenance = provenance
            if let base {
                prepared.drawing = try next.flatMap { try PhotoEditRenderer.vectors(original.source, edit: $0, base: base) } ?? base
            }
            var found = Self.hashPrepared(prepared, files: files)
            let source = ContentHash.hex(original.source)
            if !found.contains(source) { found.append(source) }
            return (prepared, found)
        }
        edits[id] = Task { @MainActor [weak self] in
            let result = await work.result
            guard let self else { return }
            defer {
                self.applying.removeAll { $0 == id }
                self.edits[id] = nil
            }
            switch result {
            case .success(let (prepared, found)):
                guard !Task.isCancelled, let index = self.media.firstIndex(where: { $0.id == id }) else {
                    files.remove(prepared.id)
                    return
                }
                self.hashes[id] = nil
                self.hashes[prepared.id] = found
                self.originals[id] = nil
                let gps = self.photoPositions.removeValue(forKey: id)
                self.photoPositions[prepared.id] = gps
                self.originals[prepared.id] = PhotoEditOrigin(source: original.source, edit: next, kept: original.kept, baseDrawing: original.baseDrawing)
                if self.live { app.guest.live?.uploads.discard(id) }
                var replacement = prepared
                replacement.fromCamera = self.media[index].fromCamera
                self.media[index] = replacement
                if self.editing == id { self.editing = nil }
                if !self.isPreview { app.postDraft.remove([id]) }
                if self.live && self.sendable(prepared.id) { app.guest.live?.uploads.add(prepared) }
            case .failure(let failure):
                self.error = (failure as? LocalizedError)?.errorDescription ?? L10n.Composer.editError
            }
        }
    }

    // MARK: Posting

    /// Press Post (web `publish`) with the chosen location.
    @discardableResult
    func publish(scheduleAt: Date? = nil, onPublished: @escaping (Bool, Bool) -> Void) async -> Bool {
        if audience == "public", media.contains(where: { $0.document?.allowsPublic == false }) {
            error = PostDocument.publicError
            return false
        }
        guard hasDraft, !overText, !pollBlocked, picker != .audio, !publishing, locating.isEmpty, !suspended, paidQuestion == nil, overQuota == nil, !hasFlags,
              let app else { return false }
        if audience == "public" {
            guard await app.learnLockdown() else { return false }
            if app.refusedInLockdown(.post) { return false }
        }
        if audience == "public" && paused {
            error = ComposerCopy.pausedError(standing)
            return false
        }
        if audience == "public" && needsMeeting { return false }
        if app.guest.active {
            // Posts are shared from an account; the draft stays here meanwhile.
            error = ComposerCopy.guestDraft
            app.guest.signupOpen = true
            return false
        }
        // Publishing (any audience) needs a subscription (any plan); the draft stays (docs/specs/subscriptions.md).
        if !isPreview, !app.mayPublish(.post) { return false }
        if publicAudio {
            // Settings can reset the decision while this composer stays open: read the device copy
            // again (PublicAudioChoice.save updates it on every change).
            let account = settingsSession?.status?.accountId
            if !isPreview, PublicAudioChoice.storageKey(account: account) != nil {
                audioChoice = PublicAudioChoice.local(account: account)
            }
            var decision = audioChoice
            if decision == nil {
                picker = .publicAudio
                decision = await withCheckedContinuation { audioNoticeAnswer = $0 }
            }
            guard decision != nil else { return false }
        }
        publishing = true
        scheduling = scheduleAt != nil
        error = ""
        blocked = nil
        held = false
        restored = false
        picker = nil
        let background = app.postingBackground
        let live = self.live
        if live { background.begin(scheduling: scheduleAt != nil) }
        defer {
            publishing = false
            scheduling = false
            posting = nil
        }
        // Attachments still being prepared (and photo edits being applied) finish first.
        while processing != nil || !edits.isEmpty {
            posting = .preparing
            if let bar { background.report(bar) }
            if let pending = processing { await pending.value } else if let edit = edits.values.first { await edit.value }
        }
        viewing = nil
        editing = nil
        let location = self.location
        let text = textWithReferences
        if PostTextLimit.isOver(text) {
            error = L10n.Composer.linksRoom
            if live { background.finish(shared: false, notify: false) }
            return false
        }
        let media = mediaForPost
        // Attachments finished preparing meanwhile: check them against the quota (and the flagged
        // items: one attached meanwhile is never sent) too.
        guard error.isEmpty, !text.isEmpty || !media.isEmpty || poll != nil, overQuota == nil, !hasFlags else {
            if live { background.finish(shared: false, notify: false) }
            return false
        }
        if live || previewPublish != nil {
            do {
                if live && crossPublic && !crossSelected.isEmpty, let session = app.bufferSession {
                    crossProblems = try await session.checkCrosspost(channels: crossSelected, text: text, prepared: media)
                    if crossTextIssue != nil {
                        picker = .audience
                        background.finish(shared: false, notify: false)
                        return false
                    }
                }
                let targets = crossTargets
                let outcome: PublishOutcome
                if let preset = previewPublish {
                    // Bare preview: answers like the server (web PostComposer.preview.ts `publishResult`).
                    try? await Task.sleep(for: .milliseconds(150))
                    outcome = preset
                } else {
                    storeTask?.cancel()
                    await saving?.value
                    let draft = draftsSynced ? draftId : nil
                    outcome = try await app.publishLivePost(text: text, audience: audience, location: location, media: media, scheduleAt: scheduleAt, poll: poll?.normalized, draftId: draft) { [weak self] stage in
                        guard let self else { return }
                        self.posting = stage
                        if let bar = self.bar { background.report(bar) }
                    }
                }
                if outcome.needsPaidAnswer {
                    // Looks like paid promotion: one quick question, then it is published as checked.
                    paidQuestion = outcome.id
                    if scheduleAt != nil {
                        paidScheduleTargets = targets
                        paidScheduleAt = scheduleAt
                        app.schedulePanel = nil
                        if live { background.finish(shared: false, notify: false) }
                        return true
                    }
                    // Buffer waits for the answer (the cross-posts stay pending until it is published).
                    startCross(outcome.id, targets: targets)
                    if live { background.finish(shared: false, notify: false) }
                    return false
                }
                if outcome.blocked {
                    blocked = outcome.moderation ?? PostModeration(reason: outcome.reason)
                    blockedId = outcome.id
                    // Strikes are never shown here; the standing only tells whether posting is restricted now.
                    if let strikes = outcome.moderation?.strikes { standing = strikes }
                    await flagItems(outcome.moderation, text: text, media: media)
                    if live { background.finish(shared: false) }
                    return false
                }
                if scheduleAt != nil {
                    guard outcome.scheduled else {
                        error = L10n.Schedule.postNotApproved
                        if live { background.finish(shared: false, notify: false) }
                        return false
                    }
                    await submitScheduledBuffer(postId: outcome.id, targets: targets)
                    app.notify(scheduleAt.map { ComposerCopy.scheduledFor($0) } ?? L10n.Schedule.postScheduled)
                } else {
                    held = outcome.held
                    startCross(outcome.id, targets: targets)
                }
            } catch {
                if CoreErrors.code(error) == "public_needs_meeting" { _ = await loadQuota() }
                if ComposerCopy.reloadsStanding(error) { Task { await loadStanding() } }
                if let text = PlanStore.shared.handle(error, reason: .post) {
                    // 402 `plan_required`: the upgrade sheet opens; the draft stays.
                    self.error = text
                } else if let name = QuotaCopy.quotaError(error) {
                    // A plan limit: say which one and when it opens again, from the fresh numbers.
                    let fresh = await loadQuota()
                    self.error = QuotaCopy.limitMessage(name, quota: fresh, hasVideo: hasVideo)
                } else {
                    self.error = CoreErrors.code(error) == "unsupported_public_document" ? PostDocument.publicError : ComposerCopy.failure(error)
                }
                background.finish(shared: false)
                return false
            }
        } else if let scheduleAt {
            do {
                try app.saveDemoPostSchedule(text: text, audience: audience, location: location, date: scheduleAt, media: media, poll: poll?.normalized)
            } catch {
                self.error = L10n.Composer.errorSaveLocal
                return false
            }
            app.notify(ComposerCopy.scheduledFor(scheduleAt))
        } else {
            // The demo's stand-in for the check's paid-promotion hint (public drafts only).
            if audience == "public" && DemoModeration.looksLikePaidPromotion(text) {
                paidQuestion = ""
                return false
            }
            guard addDemoPost(text: text, location: location, media: media) else { return false }
        }
        if live && scheduleAt != nil { background.finish(shared: false, notify: false) }
        finished(live: live && scheduleAt == nil, media: media, scheduled: scheduleAt != nil, onPublished: onPublished)
        return true
    }

    /// Marks what the check flagged: the text (highlighted until it changes) and each flagged item
    /// by its content hashes, so the same picture is never sent again from this draft (web `flagItems`).
    private func flagItems(_ moderation: PostModeration?, text: String, media: [PreparedPostMedia]) async {
        flaggedText = ComposerFlags.flaggedText(moderation, text: text, mediaCount: media.count)
        var added: [FlaggedMedia] = []
        for index in ComposerFlags.flaggedIndices(moderation, mediaCount: media.count) {
            let item = media[index]
            var known = hashes[item.id]
            if known == nil, let files = app?.postDraft.files {
                known = await Task.detached { Self.hashPrepared(item, files: files) }.value
            }
            added.append(ComposerFlags.flagged(moderation, id: item.id, hashes: known ?? []))
        }
        if !added.isEmpty { flagged += added }
    }

    /// The demo keeps the post on this device (web `addDemoPost`).
    private func addDemoPost(text: String, location: PostLocation?, media: [PreparedPostMedia], paidPartnership: Bool = false) -> Bool {
        guard let app else { return false }
        do {
            _ = try app.publishPost(text: text, audience: audience, location: location, media: media, paidPartnership: paidPartnership, poll: poll?.normalized)
            return true
        } catch {
            let underlying = error as NSError
            self.error = underlying.domain == NSCocoaErrorDomain && underlying.code == CocoaError.fileWriteOutOfSpace.rawValue
                ? L10n.Composer.errorStorage
                : L10n.Composer.errorSaveLocal
            return false
        }
    }

    /// After a post went out (or waits for review): clear the draft and say so (web `finished`).
    private func finished(live: Bool, media: [PreparedPostMedia], scheduled: Bool = false, onPublished: (Bool, Bool) -> Void) {
        guard let app else { return }
        posting = .done
        let recordedAudio = audio
        let wasHeld = held
        // Synced drafts are removed by posting; this device's drafts here.
        if let id = draftId, let store = draftsStore, !store.synced {
            storeTask?.cancel()
            let pending = saving
            saving = Task { await pending?.value; try? await store.remove(id) }
        }
        reset()
        held = wasHeld
        saveTask?.cancel()
        if !usesShareReference { app.postDraft.forget() }
        app.postDraft.remove(media.map(\.id) + (recordedAudio.map { [$0.id] } ?? []))
        onPublished(!media.isEmpty, scheduled)
        if live { app.postingBackground.finish(shared: true) }
        // The `post` moment for notification permission (docs/specs/notification-permission.md).
        if !scheduled { NotificationAskFlow.shared.moment(.post) }
        Task { await loadStanding() }
        Task { await loadQuota() }
    }

    /// The previews' Buffer connection (web crosspost-preview.ts `previewConnected`, example.org names).
    static var previewMultiAccountBuffer: BufferConnection {
        var buffer = previewBuffer(defaults: ["ch_mastodon", "ch_bluesky"])
        buffer.accounts = [BufferAccount(id: "original", keyHint: "7f3a"), BufferAccount(id: "studio", keyHint: "3c2b")]
        for index in buffer.channels.indices { buffer.channels[index].accountHint = "7f3a" }
        buffer.channels.append(BufferChannel(id: "ch_studio", service: "mastodon", name: "Ada’s studio", accountHint: "3c2b"))
        return buffer
    }

    static var previewDirectChannels: BufferConnection {
        var buffer = previewBuffer(defaults: ["ch_mastodon", "ch_bluesky"])
        buffer.accounts = [
            BufferAccount(id: "original", keyHint: "7f3a"),
            BufferAccount(id: "preview_discord", keyHint: "", provider: .discord, name: "Announcements"),
            BufferAccount(id: "preview_telegram", keyHint: "", provider: .telegram, name: "@market_news"),
        ]
        buffer.channels += [
            BufferChannel(id: "preview_discord", service: "discord", name: "Announcements"),
            BufferChannel(id: "preview_telegram", service: "telegram", name: "@market_news"),
        ]
        return buffer
    }

    static func previewBuffer(defaults: [String]) -> BufferConnection {
        BufferConnection(connected: true, keyHint: "7f3a", channels: [
            BufferChannel(id: "ch_mastodon", service: "mastodon", name: "Ada on Mastodon", handle: "ada@example.social"),
            BufferChannel(id: "ch_bluesky", service: "bluesky", name: "ada.example.org", handle: "ada.example.org"),
            BufferChannel(id: "ch_instagram", service: "instagram", type: "business", name: "ada.makes", handle: "ada.makes"),
            BufferChannel(id: "ch_linkedin", service: "linkedin", name: "Ada Example", handle: "ada-example"),
            BufferChannel(id: "ch_pinterest", service: "pinterest", name: "Ada’s boards", handle: "adaboards", supported: false),
        ], defaults: defaults)
    }

    /// After publishing a public post: send it to the chosen Buffer channels in the background (or
    /// leave it pending until it is published; web `startCross`).
    private func startCross(_ postId: String, targets: [String]) {
        guard let app, crossPublic, !postId.isEmpty, crossConnection != nil, previewBuffer == nil else { return }
        guard !targets.isEmpty else { return }
        app.sendCrossposts(postId: postId, channels: targets, mode: crossModeValue)
    }

    private var crossDefaultsKey: String? {
        guard settingsSession != nil else { return nil }
        return audienceKey.isEmpty ? nil : audienceKey + ".crosspost"
    }

    private var pendingCrossDefaults: [String]? {
        crossDefaultsKey.flatMap { UserDefaults.standard.stringArray(forKey: $0) }
    }

    /// Remember the picker's choice as the account's defaults (encrypted settings, every device).
    func chooseCross(defaults: [String]) {
        cross = defaults
        guard previewBuffer == nil else { return }
        let key = crossDefaultsKey
        if let key { UserDefaults.standard.set(defaults, forKey: key) }
        app?.chooseBuffer(defaults: defaults) {
            guard let key, UserDefaults.standard.stringArray(forKey: key) == defaults else { return }
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    /// What each chosen platform would refuse (the core's check; previews: a rough stand-in).
    func checkCross() async {
        guard crossPublic, !crossSelected.isEmpty else { return }
        let kinds = media.map { $0.isVideo ? "video" : "image" }
        if previewBuffer != nil {
            var out: [String: [CrosspostProblem]] = [:]
            for channel in crossChannels where crossSelected.contains(channel.id) {
                let limit = ["bluesky": 300, "mastodon": 500, "instagram": 2196, "linkedin": 3000][channel.service] ?? .max
                let count = trimmed.count
                var list: [CrosspostProblem] = []
                if count > limit {
                    list.append(CrosspostProblem(blocks: true, text: "\(Crosspost.serviceName(channel.service)) allows \(limit) characters; this post has \(count).", constraint: "text")) // i18n-ignore: preview fixture
                }
                if channel.service == "instagram" && kinds.isEmpty {
                    list.append(CrosspostProblem(blocks: true, text: "Instagram needs a photo or video.", constraint: "needs_media")) // i18n-ignore: preview fixture
                }
                if channel.service == "mastodon" && media.count > 4 {
                    list.append(CrosspostProblem(blocks: true, text: "allows up to 4 photos", attachment: 4)) // i18n-ignore: preview fixture
                }
                out[channel.id] = list
            }
            crossProblems = out
            return
        }
        let key = crossCheckKey
        guard let live = app?.bufferSession,
              let problems = try? await live.checkCrosspost(channels: crossSelected, text: trimmed, prepared: media),
              !Task.isCancelled, crossCheckKey == key else { return }
        crossProblems = problems
    }

    /// "Is this a paid partnership or ad?": yes adds the label, no posts it unlabelled (web `answerPaid`).
    private func submitScheduledBuffer(postId: String, targets: [String]) async {
        guard !targets.isEmpty, let app else { return }
        let bufferTargets = targets.filter { id in
            !crossChannels.contains { $0.id == id && ["discord", "telegram"].contains($0.service) }
        }
        let accepted: Bool
        if let live = app.bufferSession, !bufferTargets.isEmpty {
            accepted = (try? await live.scheduleBuffer(postId: postId, channels: bufferTargets)) == true
        } else {
            accepted = false
        }
        if !accepted || bufferTargets.count != targets.count { app.notify(L10n.Schedule.bufferFailed) }
    }

    func answerPaid(_ paid: Bool, onPublished: @escaping (Bool, Bool) -> Void) async {
        guard let question = paidQuestion, !answeringPaid, let app else { return }
        answeringPaid = true
        error = ""
        defer { answeringPaid = false }
        let media = self.media
        if !question.isEmpty {
            do {
                let status = try await app.setPaidPartnership(question, paid: paid)
                if let targets = paidScheduleTargets {
                    guard status == "scheduled" else { self.error = L10n.Schedule.postNotApproved; return }
                    paidScheduleTargets = nil
                    await submitScheduledBuffer(postId: question, targets: targets)
                    app.notify(paidScheduleAt.map { ComposerCopy.scheduledFor($0) } ?? L10n.Schedule.postScheduled)
                    paidScheduleAt = nil
                    finished(live: false, media: media, scheduled: true, onPublished: onPublished)
                    return
                }
                if let status, status != "published" { held = true }
                app.markPostPublished(question)
                if !held { app.notify(paid ? PaidPartnershipCopy.sharedLabelled : PaidPartnershipCopy.shared) }
                // Published now: send the cross-posts that waited for the answer.
                if !held { app.resumeCrosspostsNow() }
            } catch {
                self.error = PaidPartnershipCopy.answerFailed
                return
            }
            paidQuestion = nil
            finished(live: false, media: media, onPublished: onPublished)
            return
        }
        guard addDemoPost(text: textWithReferences, location: location, media: media, paidPartnership: paid) else { return }
        paidQuestion = nil
        finished(live: false, media: media, onPublished: onPublished)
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
        // Restrictions only (strikes stay private: Settings → Moderation status).
        func standing(_ count: Int, review: Bool = false) -> ModerationStanding {
            ModerationStanding(activeStrikes: count, strikes: [],
                               publicPostsUntil: count == 2 ? Date(timeIntervalSinceNow: 7 * day) : nil,
                               suspendedUntil: count >= 3 ? Date(timeIntervalSinceNow: 30 * day) : nil,
                               next: count == 1 ? "public_pause" : "suspension",
                               suspendedFlag: count >= 3, reviewPending: count >= 3 && review)
        }
        let threat = "It looks like a threat of violence." // i18n-ignore: preview fixture
        let graphic = "It shows or glorifies graphic violence." // i18n-ignore: preview fixture
        /// The check's answer to a public post: flagged text and/or media by index (posting.md "Strikes").
        func blockedAnswer(_ category: String, _ reason: String, text flagText: Bool, media flagMedia: [Int]) -> PublishOutcome {
            PublishOutcome(id: "rejected-post", status: PostStatus.blocked.rawValue, reason: reason,
                           moderation: PostModeration(outcome: "block", category: category, reason: reason,
                                                      statement: DemoModeration.statement("not_published", category: category, reason: reason, postId: "rejected-post"),
                                                      flagged: ModerationFlagged(text: flagText, media: flagMedia), attemptStrike: false))
        }
        switch name {
        case "questionnaire":
            audience = "public"
            poll = PostPollDefinition(questions: [
                .init(prompt: "What should we call the neighbourhood garden?", options: ["The Harbour", "The Greenhouse", "The Orchard"]), // i18n-ignore: preview fixture
                .init(prompt: "When should we meet?", options: ["Saturday", "Sunday"]), // i18n-ignore: preview fixture
            ])
        case "audioClip", "publicAudioClip":
            if name == "publicAudioClip" { audience = "public" }
            text = "Notes from the garden." // i18n-ignore: preview fixture
            var clip = PreparedPostMedia(kind: .audio, fileExtension: "wav", width: 0, height: 0, duration: 7)
            clip.audioTranscript = PostAudioTranscript(text: "The first seedlings are ready to move outside.", lang: "en") // i18n-ignore: preview fixture
            appendTranscript(from: clip)
            attachAudio(clip)
        case "uploading":
            text = "Picnic photos from Sunday." // i18n-ignore: preview fixture
            media = photos
            previewUploads = ["photo-a": MediaUploadState(phase: .uploading, done: 3, total: 8),
                              "photo-b": MediaUploadState(phase: .waiting, done: 0, total: 6)]
        case "preparingVideo":
            text = "The lake at dusk." // i18n-ignore: preview fixture
            preparing = [PreparingTile(id: "clip", video: true, progress: 0.42)]
        case "posting":
            text = "Picnic photos from Sunday." // i18n-ignore: preview fixture
            media = photos
            previewUploads = ["photo-a": MediaUploadState(phase: .uploaded, done: 8, total: 8),
                              "photo-b": MediaUploadState(phase: .uploading, done: 2, total: 6)]
            publishing = true
            posting = .uploading(done: 10, total: 14, file: 2, files: 2)
        case "checking":
            text = "Lovely morning at the market." // i18n-ignore: sample post body // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            media = Array(photos.suffix(1))
            previewUploads = ["photo-b": MediaUploadState(phase: .uploaded, done: 6, total: 6)]
            publishing = true
            posting = .checking
        // A rejected public post: the flagged text is highlighted, the flagged image marked (Post waits).
        case "blockedText":
            text = "I know where you live." // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            flaggedText = FlaggedText(text: text, category: "threat", reason: threat)
            let answer = blockedAnswer("threat", threat, text: true, media: [])
            blocked = answer.moderation
            blockedId = answer.id
        case "flaggedImage":
            text = "Evening sky." // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            media = photos
            previewUploads = ["photo-a": MediaUploadState(phase: .uploaded, done: 1, total: 1),
                              "photo-b": MediaUploadState(phase: .uploaded, done: 1, total: 1)]
            flagged = [FlaggedMedia(hashes: [], ids: ["photo-a"], category: "violence", reason: graphic)]
            let answer = blockedAnswer("violence", graphic, text: false, media: [0])
            blocked = answer.moderation
            blockedId = answer.id
        // Pressing Post answers like the server: the first image (or the text) is flagged.
        case "flagImageOnPost":
            text = "Evening sky." // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            previewPublish = blockedAnswer("violence", graphic, text: false, media: [0])
        case "flagTextOnPost":
            text = "I know where you live." // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            previewPublish = blockedAnswer("threat", threat, text: true, media: [])
        // Buffer connected (synthetic channels, web crosspost-preview.ts): the picker on a long
        // public draft with what Bluesky and Instagram would refuse; a public draft with the
        // default channels (summary line); a Met draft with the button disabled and the reason.
        case "crosspostPicker", "composerCompact":
            let compact = name == "composerCompact"
            text = compact ? "Market day!" : "Market day! " + String(repeating: "Fresh bread, cheese and the first oranges of the season. ", count: 6) // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            previewBuffer = Self.previewBuffer(defaults: compact ? ["ch_mastodon", "ch_bluesky"] : ["ch_mastodon", "ch_bluesky", "ch_instagram"])
            media = (0..<5).compactMap { i in
                try? PostMediaPreparation.stripes(id: "market-\(i)", colours: i.isMultiple(of: 2)
                    ? [0x2f6f8f, 0xe0a23a, 0x5a8f52, 0xc45a3c] : [0x7b5ea7, 0xf2c14e, 0x3d9970, 0xe4572e], files: files)
            }
            if !compact { picker = .audience }
        case "crosspostDirect", "crosspostDirectQueue":
            text = "Lovely morning at the market." // i18n-ignore: sample post body
            audience = "public"
            previewPublic = true
            var connection = Self.previewDirectChannels
            if name == "crosspostDirectQueue" { connection.mode = .queue }
            previewBuffer = connection
            picker = .audience
        case "crosspostMultiAccount":
            text = "Lovely morning at the market." // i18n-ignore: sample post body
            audience = "public"
            previewPublic = true
            previewBuffer = Self.previewMultiAccountBuffer
            picker = .audience
        case "crosspostPublic":
            text = "Lovely morning at the market." // i18n-ignore: sample post body // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            previewBuffer = Self.previewBuffer(defaults: ["ch_mastodon", "ch_bluesky"])
        case "crosspostPrivate":
            text = "Dinner with the climbing group." // i18n-ignore: preview fixture
            previewPublic = true
            previewBuffer = Self.previewBuffer(defaults: ["ch_mastodon", "ch_bluesky"])
        case "photoLocation":
            text = "A coastal walk." // i18n-ignore: preview fixture
            media = Array(photos.prefix(1))
            if let photo = media.first { photoPositions[photo.id] = GeoPoint(latitude: 38.711, longitude: -9.141) }
        case "publicPaused":
            text = "Back at the market." // i18n-ignore: preview fixture
            previewPublic = true
            picker = .audience
            self.standing = standing(2)
        case "suspended":
            self.standing = standing(3)
        case "suspendedReview":
            self.standing = standing(3, review: true)
        // A public draft that looks like paid promotion, a normal one, and the question itself.
        case "promoDraft", "paidQuestion":
            text = "Sponsored by Lakeside Coffee: use my code LAKE10 for a free refill." // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            if name == "paidQuestion" { paidQuestion = "" }
        case "normalPublicDraft":
            text = "Lovely morning at the market." // i18n-ignore: sample post body // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
        case "restored":
            text = "Half-written post about the picnic" // i18n-ignore: preview fixture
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
            text = "Lovely morning at the market." // i18n-ignore: sample post body // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            media = Array(photos.suffix(1))
            previewUploads = ["photo-b": MediaUploadState(phase: .uploaded, done: 6, total: 6)]
            quota = Self.previewQuota([.publicPosts: (12, 8), .publicMedia: (2, 2)])
        case "needsMeeting":
            text = "Open workshop on Saturday." // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            var waiting = Self.previewQuota([:])
            waiting.needsMeeting = true
            quota = waiting
        case "quotaPrivate":
            text = "Picnic photos from Sunday." // i18n-ignore: preview fixture
            media = photos
            quota = Self.previewQuota([.privatePosts: (298, 0), .privateMedia: (12, 4)])
        // Plenty left: no note at all (the server enforces the limits in the background).
        case "quotaPlenty":
            text = "Picnic photos from Sunday." // i18n-ignore: preview fixture
            media = photos
            quota = Self.previewQuota([.privatePosts: (41, 0), .privateMedia: (12, 4)])
        // A video with a full day of photo units: videos have their own allowance, so it can be posted.
        case "quotaVideo":
            text = "The lake at dusk." // i18n-ignore: preview fixture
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
            text = "First post!" // i18n-ignore: preview fixture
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
            text = "One more for today." // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            quota = Self.previewQuota([.publicPosts: (10, 10)])
        // Upload-time AI check of a public draft (owner decision, 29 Nov 2026).
        case "aiDeclared":
            text = "Generatively edited photo." // i18n-ignore: preview fixture
            audience = "public"
            previewPublic = true
            media = Array(photos.prefix(1))
            if !media.isEmpty { media[0].aiProvenance = .iptc }
            previewUploads = ["photo-a": MediaUploadState(phase: .uploaded, done: 8, total: 8)]
            // No preview verdict: the label comes from the declaration itself (`ai(_:)`).
        case "aiChecking", "aiLabelled", "aiPrivate", "aiFailed":
            text = "Market morning." // i18n-ignore: preview fixture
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
        // The shared place picker (web PostComposer.preview.ts located/cityOnly, PlacePicker.preview.ts
        // post/postEmpty): a nearby venue chosen (tap the chip to change it, × to remove it), just
        // the city, the picker open at the venue, and the picker before any lookup.
        case "located", "pickerPost":
            text = "Soldering evening." // i18n-ignore: preview fixture
            place = MeetingPlace(name: "xHain Hack & Makespace", city: "Berlin", country: "Germany", // i18n-ignore: preview fixture
                                 latitude: 52.51321, longitude: 13.45371, source: "nearby")
            location = PostLocation.make(precision: "exact", label: "xHain Hack & Makespace, Berlin", latitude: 52.51321, longitude: 13.45371) // i18n-ignore: preview fixture
            if name == "pickerPost" { picker = .location }
        case "cityOnly":
            text = "Soldering evening." // i18n-ignore: preview fixture
            location = PostLocation.make(precision: "city", label: "Berlin", latitude: 52.52, longitude: 13.405) // i18n-ignore: preview fixture
        case "pickerPostEmpty":
            picker = .location
        // The photo editor on an original stand-in photo (web PhotoEditor.preview.ts default/edited).
        case "photoEditor", "photoEditorEdited":
            guard let data = try? PhotoEditorPreview.standIn(),
                  let photo = try? PostMediaProcessing.photo(data, id: "photo-edit", files: files) else { break }
            media = [photo]
            originals[photo.id] = PhotoEditOrigin(source: data, edit: name == "photoEditorEdited" ? PhotoEditorPreview.edited : nil)
            viewing = 0
            editing = photo.id
        case "quotaMediaReached":
            text = "Picnic photos from Sunday." // i18n-ignore: preview fixture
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
