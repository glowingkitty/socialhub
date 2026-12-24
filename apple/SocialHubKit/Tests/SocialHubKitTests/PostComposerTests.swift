// The composer's testable logic (web PostComposer.tsx, post-uploads.ts, post-draft-store.ts,
// post-video.ts, demo-post-media.ts): photo variant sizes, the video policy, the moderation and
// strike wording, the posting bar, the background upload queue against a fake core, and the
// draft's round trip through Application Support.
import XCTest
@testable import SocialHubKit

/// A scripted core for the upload queue alone.
/// `chunks` per file; `failOnce` fails one op once; `holdParts` holds `media_upload_part`.
final class FakeUploadCore: @unchecked Sendable {
    let lock = NSLock()
    var calls: [(op: String, args: JSONValue, bytes: Data?)] = []
    var chunks = 3
    var handles = 0
    var failOnce: String?
    /// Holds `media_upload_part` until released (to remove an attachment mid-upload).
    var gate: CheckedContinuation<Void, Never>?
    var holdParts = false
    /// `media_ai_check`'s answer, a failure instead, or held until `releaseAi()`.
    var aiAnswer: JSONValue = ["ai": .bool(true)]
    var aiFails = false
    var holdAi = false
    var aiGate: CheckedContinuation<Void, Never>?

    func ops() -> [String] { lock.withLock { calls.map(\.op) } }

    func call(_ op: String, _ args: JSONValue, _ bytes: Data?) async throws -> JSONValue {
        if op == "media_upload_part", lock.withLock({ holdParts }) {
            await withCheckedContinuation { continuation in lock.withLock { gate = continuation } }
        }
        if op == "media_ai_check", lock.withLock({ holdAi }) {
            lock.withLock { calls.append((op, args, bytes)) }
            await withCheckedContinuation { continuation in lock.withLock { aiGate = continuation } }
            return lock.withLock { aiAnswer }
        }
        return try lock.withLock {
            calls.append((op, args, bytes))
            if failOnce == op {
                failOnce = nil
                throw CoreError("transport_failed")
            }
            switch op {
            case "media_begin":
                handles += 1
                return ["handle": .string("h\(handles)"), "chunks": .number(Double(chunks))]
            case "media_upload_part":
                let done = min(chunks, (args["first"].int ?? 0) + (args["count"].int ?? 1))
                return ["done": .number(Double(done)), "total": .number(Double(chunks)), "complete": .bool(done >= chunks)]
            case "media_ai_check":
                if aiFails { throw CoreError("503: provider_unavailable") }
                return aiAnswer
            default: return [:]
            }
        }
    }

    func releaseAi() {
        lock.withLock {
            holdAi = false
            aiGate?.resume()
            aiGate = nil
        }
    }

    func release() {
        lock.withLock {
            holdParts = false
            gate?.resume()
            gate = nil
        }
    }
}


@MainActor
final class PostComposerTests: XCTestCase {
    /// A prepared attachment with small fake files on disk (3 MiB claimed: 3 chunks estimated).
    static func prepared(_ files: PostDraftFiles, kind: PreparedPostMedia.Kind, id: String = UUID().uuidString) throws -> PreparedPostMedia {
        let video = kind == .video
        let item = PreparedPostMedia(id: id, kind: kind, fileExtension: video ? "mp4" : "jpg", width: 1280, height: 960,
                                     duration: video ? 12 : nil, hasPoster: video, keyframes: video ? 4 : 0,
                                     fileBytes: 3 * PostMediaLimits.chunkBytes)
        try files.write(Data("full-\(id)".utf8), item, .full)
        try files.write(Data("thumb-\(id)".utf8), item, .thumb)
        try files.write(Data("feed-\(id)".utf8), item, .feed)
        if video {
            try files.write(Data("poster-\(id)".utf8), item, .poster)
            for index in 0..<4 { try files.write(Data("key\(index)-\(id)".utf8), item, .keyframe(index)) }
        }
        return item
    }

    // MARK: Photo variants

    func testOnlyAnAILabelledPublicDraftUsesMarkedBytes() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = PostDraftFiles(directory: root)
        let item = try Self.prepared(files, kind: .image)
        let fixture = FakeUploadCore()
        let uploads = PostUploadQueue(files: files, core: fixture.call)

        let publicHandles = try await uploads.ready([item], publicDraft: true)
        XCTAssertEqual(publicHandles, ["h2"])

        uploads.syncAi([item.id], publicDraft: false)
        let privateHandles = try await uploads.ready([item])
        XCTAssertEqual(privateHandles, ["h3"])
        XCTAssertEqual(fixture.calls.filter { $0.op == "media_begin" }.map { $0.args["ai"].bool }, [nil, true, nil])
        XCTAssertEqual(fixture.ops().filter { $0 == "media_ai_check" }.count, 1)
    }

    func testPhotoVariantsKeepTheAspectRatioAndNeverUpscale() {
        XCTAssertEqual(PostImageVariant.allCases.map(\.maxEdge), [480, 1280, 2560])
        XCTAssertEqual(PostImageVariant.thumb.size(width: 4032, height: 3024), PixelSize(width: 480, height: 360))
        XCTAssertEqual(PostImageVariant.feed.size(width: 4032, height: 3024), PixelSize(width: 1280, height: 960))
        XCTAssertEqual(PostImageVariant.full.size(width: 4032, height: 3024), PixelSize(width: 2560, height: 1920))
        XCTAssertEqual(PostImageVariant.full.size(width: 3024, height: 4032), PixelSize(width: 1920, height: 2560))
        XCTAssertEqual(PostImageVariant.full.size(width: 1000, height: 800), PixelSize(width: 1000, height: 800), "never upscaled")
        XCTAssertEqual(PostImageVariant.thumb.size(width: 10_000, height: 10), PixelSize(width: 480, height: 1), "at least 1 px")
        XCTAssertEqual(PostImageVariant.thumb.maxBytes, 1024 * 1024)
        XCTAssertEqual(PostImageVariant.feed.maxBytes, 2 * 1024 * 1024)
        XCTAssertNil(PostImageVariant.full.maxBytes)
        XCTAssertEqual(PostMediaLimits.qualitySteps, [0.82, 0.7, 0.58, 0.46, 0.34])
    }

    // MARK: Video policy

    func testVideoDisplayPixelsRejectNonFiniteAndEmptyEdges() {
        XCTAssertEqual(PostVideoPolicy.displayPixels(1920), 1920)
        XCTAssertEqual(PostVideoPolicy.displayPixels(-1080.4), 1080, "a rotation transform can make an edge negative")
        XCTAssertNil(PostVideoPolicy.displayPixels(.nan))
        XCTAssertNil(PostVideoPolicy.displayPixels(.infinity))
        XCTAssertNil(PostVideoPolicy.displayPixels(-.infinity))
        XCTAssertNil(PostVideoPolicy.displayPixels(0))
        XCTAssertNil(PostVideoPolicy.displayPixels(0.3))
        XCTAssertNil(PostVideoPolicy.displayPixels(1e300))
    }

    func testVideoTargetSizeAndBitrate() {
        XCTAssertEqual(PostVideoPolicy.targetSize(width: 3840, height: 2160).size, PixelSize(width: 1920, height: 1080))
        XCTAssertEqual(PostVideoPolicy.targetSize(width: 2160, height: 3840).size, PixelSize(width: 1080, height: 1920))
        XCTAssertEqual(PostVideoPolicy.targetSize(width: 1440, height: 1440).size, PixelSize(width: 1080, height: 1080))
        let small = PostVideoPolicy.targetSize(width: 1280, height: 720)
        XCTAssertEqual(small.size, PixelSize(width: 1280, height: 720))
        XCTAssertFalse(small.scaled)
        XCTAssertEqual(PostVideoPolicy.targetSize(width: 1921, height: 1081).size, PixelSize(width: 1918, height: 1080), "even sizes")
        XCTAssertEqual(PostVideoPolicy.targetBitrate(width: 1920, height: 1080, sourceBitrate: nil), 4_500_000)
        XCTAssertEqual(PostVideoPolicy.targetBitrate(width: 1280, height: 720, sourceBitrate: 0), 2_500_000)
        XCTAssertEqual(PostVideoPolicy.targetBitrate(width: 1920, height: 1080, sourceBitrate: 3_000_000), 3_000_000, "never above the source")
    }

    func testVideoPlanRemuxesOnlyWithinThePolicy() throws {
        let fine = PostVideoSource(codec: "avc1", width: 1920, height: 1080, fps: 30, bitrate: 4_000_000, duration: 20, audioCodec: "aac")
        XCTAssertEqual(try PostVideoPolicy.plan(fine), .remux)
        var hevc = fine
        hevc.codec = "hvc1"
        XCTAssertEqual(try PostVideoPolicy.plan(hevc), .transcode(PostVideoTarget(size: PixelSize(width: 1920, height: 1080), bitrate: 4_000_000, fps: 30)))
        var fast = fine
        fast.fps = 60
        guard case .transcode(let target) = try PostVideoPolicy.plan(fast) else { return XCTFail("60 fps is transcoded") }
        XCTAssertEqual(target.fps, 30)
        XCTAssertEqual(target.keyframeInterval, 60, "a key frame every 2 s")
        XCTAssertEqual(target.audioBitrate, 128_000)
        var hdr = fine
        hdr.hdr = true
        XCTAssertNotEqual(try PostVideoPolicy.plan(hdr), .remux, "HDR becomes SDR BT.709")
        var heavy = fine
        heavy.bitrate = 12_000_000
        XCTAssertEqual(try PostVideoPolicy.plan(heavy), .transcode(PostVideoTarget(size: PixelSize(width: 1920, height: 1080), bitrate: 4_500_000, fps: 30)))
        var big = fine
        big.width = 3840; big.height = 2160; big.bitrate = 40_000_000
        XCTAssertEqual(try PostVideoPolicy.plan(big), .transcode(PostVideoTarget(size: PixelSize(width: 1920, height: 1080), bitrate: 4_500_000, fps: 30)))
        var alac = fine
        alac.audioCodec = "alac"
        XCTAssertNotEqual(try PostVideoPolicy.plan(alac), .remux)
        var silent = fine
        silent.audioCodec = nil
        XCTAssertEqual(try PostVideoPolicy.plan(silent), .remux)
    }

    func testVideoLimits() {
        XCTAssertEqual(PostMediaLimits.maxVideoSeconds, 180)
        var long = PostVideoSource(codec: "avc1", width: 1280, height: 720, fps: 30, bitrate: 2_000_000, duration: 181)
        XCTAssertThrowsError(try PostVideoPolicy.plan(long)) { XCTAssertEqual($0 as? PostVideoError, .tooLong) }
        long.duration = 180.4
        XCTAssertNoThrow(try PostVideoPolicy.plan(long), "half a second of grace")
        XCTAssertEqual(PostVideoError.tooLong.localizedDescription, "Videos can be up to 3 minutes long.")
        let huge = PostVideoSource(codec: "avc1", width: 1280, height: 720, fps: 30, bitrate: 1, duration: 5, bytes: 5 * 1024 * 1024 * 1024)
        XCTAssertThrowsError(try PostVideoPolicy.plan(huge)) { XCTAssertEqual($0 as? PostVideoError, .tooLarge) }
        XCTAssertEqual(PostVideoError.tooLarge.localizedDescription, "This video is too large.")
        XCTAssertEqual(PostVideoPolicy.preparingShare(transcoded: 0.5), 0.46, accuracy: 0.0001)
    }

    // MARK: Wording

    func testViolationLabelsMatchTheWeb() {
        XCTAssertEqual(ComposerCopy.violationLabels.count, 10)
        let expected = [
            ("threat", "threat of violence"), ("hate", "hate or racism"), ("harassment", "harassment or bullying"),
            ("violence", "graphic violence"), ("sexual", "sexual content"), ("child_safety", "endangering a child"),
            ("self_harm", "encouraging self-harm"), ("disinformation", "false conspiracy claims"),
            ("toxic", "insulting or abusive content"), ("spam", "spam or advertising"),
        ]
        for (category, label) in expected { XCTAssertEqual(ComposerCopy.violationLabel(category), label) }
        XCTAssertEqual(ComposerCopy.violationLabel("other"), "content that isn’t allowed")
        XCTAssertEqual(ComposerCopy.violationLabel(nil), "content that isn’t allowed")
        XCTAssertEqual(ComposerCopy.blockedHeading(PostModeration(category: "threat")),
                       "This post violates the community guidelines: threat of violence")
    }

    /// Strikes are private (owner decision, 30 Nov 2026): the composer only says when posting
    /// works again while a restriction is active (web PostComposer `restriction`, `pausedNote`).
    func testRestrictionSentencesMatchTheWebAndNameNoStrikes() {
        let utc = TimeZone(identifier: "UTC")!
        let now = LivePosts.date("2026-11-28T10:00:00Z")!
        let week = LivePosts.date("2026-12-05T10:00:00Z")!
        let month = LivePosts.date("2026-12-28T10:00:00Z")!
        let suspended = ModerationStanding(activeStrikes: 3, publicPostsUntil: week, suspendedUntil: month)
        XCTAssertEqual(ComposerCopy.restriction(suspended, now: now, timeZone: utc),
                       "Posting is paused for your account. You can post again on 28 December 2026.")
        let review = ModerationStanding(activeStrikes: 3, suspendedUntil: month, suspendedFlag: true, reviewPending: true)
        XCTAssertEqual(ComposerCopy.restriction(review, now: now, timeZone: utc),
                       "Posting is paused for your account. You can post again once a person has reviewed it, not before 28 December 2026.")
        let reviewOnly = ModerationStanding(activeStrikes: 3, suspendedFlag: true, reviewPending: true)
        XCTAssertEqual(ComposerCopy.restriction(reviewOnly, now: now, timeZone: utc),
                       "Posting is paused for your account. You can post again once a person has reviewed it.")
        XCTAssertEqual(ComposerCopy.restriction(ModerationStanding(activeStrikes: 2, publicPostsUntil: week), now: now), "")
        XCTAssertEqual(ComposerCopy.restriction(ModerationStanding(activeStrikes: 1), now: now), "", "one strike: nothing in the composer")
        let paused = ModerationStanding(activeStrikes: 2, publicPostsUntil: week)
        XCTAssertTrue(paused.publicPaused(now: now))
        XCTAssertFalse(suspended.publicPaused(now: now), "suspension wins over the pause")
        XCTAssertEqual(ComposerCopy.pausedFirst(paused, timeZone: utc),
                       "Public posting is paused for your account. You can post publicly again on 5 December 2026.")
        XCTAssertEqual(ComposerCopy.pausedSecond,
                       "Met and Close friends posts work as usual. Details are in Settings → Account and profile → Moderation status.")
        XCTAssertEqual(ComposerCopy.restrictionDetail,
                       "You can still read posts and chat. Details are in Settings → Account and profile → Moderation status.")
        XCTAssertEqual(ComposerCopy.pausedError(paused, timeZone: utc),
                       "You can post publicly again on 5 December 2026. Choose Met or Close friends meanwhile.")
        for text in [ComposerCopy.restriction(suspended, now: now), ComposerCopy.restriction(review, now: now), ComposerCopy.pausedFirst(paused),
                     ComposerCopy.pausedSecond, ComposerCopy.restrictionDetail, ComposerCopy.pausedError(paused),
                     ComposerCopy.blockedHint(media: true, text: true)] {
            XCTAssertFalse(text.lowercased().contains("strike"), text)
            XCTAssertFalse(text.lowercased().contains("violation"), text)
        }
        XCTAssertEqual(ComposerCopy.restored, "Your post wasn’t finished. It’s still here.")
        XCTAssertEqual(ComposerCopy.held, "Your post is waiting for review. Only you can see it until then.")
    }

    func testBlockedHintAndFlagNotes() {
        XCTAssertEqual(ComposerCopy.blockedHint(media: true, text: true),
                       "It wasn’t published. Change the highlighted text and remove the marked image, then post again.")
        XCTAssertEqual(ComposerCopy.blockedHint(media: true, text: false), "It wasn’t published. Remove the marked image and post again.")
        XCTAssertEqual(ComposerCopy.blockedHint(media: false, text: true), "It wasn’t published. Change the highlighted text and post again.")
        XCTAssertEqual(ComposerCopy.blockedHint(media: false, text: false), "It wasn’t published. You can edit it and try again.")
        let text = ComposerCopy.textFlagNote(category: "threat", reason: "It looks like a threat of violence.")
        XCTAssertEqual(text.heading, "This text breaks the community guidelines: threat of violence.")
        XCTAssertEqual(text.detail, "It looks like a threat of violence. Change it to post.")
        let one = ComposerCopy.mediaFlagNote(count: 1, category: "violence", reason: "It shows or glorifies graphic violence.")
        XCTAssertEqual(one.heading, "The marked image breaks the community guidelines: graphic violence.")
        XCTAssertEqual(one.detail, "It shows or glorifies graphic violence. Remove it to post.")
        let two = ComposerCopy.mediaFlagNote(count: 2, category: nil, reason: "")
        XCTAssertEqual(two.heading, "The marked images break the community guidelines: content that isn’t allowed.")
        XCTAssertEqual(two.detail, "Remove them to post.")
        XCTAssertEqual(ComposerCopy.removeFlagged(video: false), "Remove this image")
        XCTAssertEqual(ComposerCopy.removeFlagged(video: true), "Remove this video")
    }

    func testFailureSentences() {
        XCTAssertEqual(ComposerCopy.failure(CoreError("403: public_posting_paused")),
                       "Public posting is paused for now. Choose Met or Close friends, or post publicly later. Your draft is still here.")
        XCTAssertEqual(ComposerCopy.failure(CoreError("403: account_suspended")), "")
        XCTAssertEqual(ComposerCopy.failure(CoreError("429: post_rate_limited")),
                       "That’s too many posts in a short time. Your draft is still here.")
        XCTAssertEqual(ComposerCopy.failure(CoreError("upload_failed")),
                       "Couldn’t upload your media. Check your connection and press Post to try again.")
        XCTAssertEqual(ComposerCopy.failure(CoreError("transport_failed")), "Couldn’t share this post. Your draft is still here.")
        XCTAssertTrue(ComposerCopy.reloadsStanding(CoreError("403: account_suspended")))
        XCTAssertFalse(ComposerCopy.reloadsStanding(CoreError("429: post_rate_limited")))
    }

    func testLimitsNameWhatIsFullAndWhenPostingWorksAgain() {
        let utc = TimeZone(identifier: "UTC")!
        let now = ISO8601DateFormatter().date(from: "2026-12-23T21:12:00Z")!
        func text(_ raw: String) -> String? { PostLimitCopy.message(CoreError(raw), now: now, timeZone: utc) }
        XCTAssertEqual(CoreError(#"429: scheduled_day_full {"day":"2026-12-26","limit":10}"#).code, "scheduled_day_full")
        XCTAssertEqual(text(#"429: scheduled_day_full {"day":"2026-12-26","limit":10,"period":"day","quota":"posts"}"#),
                       "26 December already has 10 posts, the daily limit of your plan. Pick another day. Your draft is still here.")
        XCTAssertEqual(text(#"429: scheduled_day_full {"day":"2026-12-26","period":"month","quota":"public_media","resets_at":"2027-01-01T00:00:00+00:00"}"#),
                       "Your plan’s limit for that month is used up. Pick 1 January or later. Your draft is still here.")
        XCTAssertEqual(text(#"429: scheduled_waiting_full {"limit":100}"#),
                       "You have 100 scheduled posts waiting, the most at once. When one goes out or you delete one, you can schedule more. Your draft is still here.")
        XCTAssertEqual(text(#"429: quota_posts {"limit":10,"period":"day","retry_after":10080}"#),
                       "That’s 10 posts today. You can post again tomorrow. Your draft is still here.")
        let soon = text(#"429: post_rate_limited {"retry_after":60}"#) ?? ""
        XCTAssertTrue(soon.contains("13"), soon)
        XCTAssertFalse(soon.contains("December"), soon)
        let later = text(#"429: post_rate_limited {"retry_after":73680}"#) ?? ""
        XCTAssertTrue(later.contains("24"), later)
        for raw in ["429: post_rate_limited", "429: scheduled_post_limit", "429: something_new"] {
            XCTAssertFalse(text(raw)?.contains("minutes") ?? true, "no time is claimed without one")
        }
        XCTAssertNil(text("transport_failed"))
    }

    func testPostingBarCoversPreparingUploadingCheckingAndDone() {
        let video = [PreparingShare(video: true, progress: 0.42)]
        XCTAssertEqual(ComposerCopy.postingBar(.preparing, preparing: video, media: []), PostingBar(value: 4, label: "Preparing video… 42%"))
        XCTAssertEqual(ComposerCopy.postingBar(.preparing, preparing: [], media: [false]), PostingBar(value: 10, label: "Preparing media… 100%"))
        XCTAssertEqual(ComposerCopy.postingBar(.uploading(done: 10, total: 14, file: 2, files: 2), preparing: [], media: [false, false]),
                       PostingBar(value: 64, label: "Uploading photo 2 of 2… 71%"))
        XCTAssertEqual(ComposerCopy.postingBar(.uploading(done: 1, total: 4, file: 1, files: 1), preparing: [], media: [true]),
                       PostingBar(value: 29, label: "Uploading video… 25%"))
        XCTAssertEqual(ComposerCopy.postingBar(.uploading(done: 0, total: 0, file: 1, files: 1), preparing: [], media: [false]),
                       PostingBar(value: 10, label: "Uploading photo… 0%"))
        XCTAssertEqual(ComposerCopy.postingBar(.checking, preparing: [], media: []), PostingBar(value: 90, label: "Publishing…"))
        XCTAssertEqual(ComposerCopy.postingBar(.sending, preparing: [], media: []), PostingBar(value: 90, label: "Sharing your post…"))
        XCTAssertEqual(ComposerCopy.postingBar(.done, preparing: [], media: []), PostingBar(value: 100, label: "Posted."))
        XCTAssertEqual(ComposerCopy.tileLabel(ComposerCopy.preparing(video: true), share: 0.42), "Preparing video… 42%")
        XCTAssertEqual(ComposerCopy.tileLabel(ComposerCopy.uploading, share: 3.0 / 8.0), "Uploading… 38%")
    }

    // MARK: Uploads

    func queue(_ core: FakeUploadCore, signedIn: Bool = true) -> PostUploadQueue {
        PostUploadQueue(files: PostDraftStore.temporary().files, core: { op, args, bytes in try await core.call(op, args, bytes) },
                        canUpload: { signedIn })
    }

    func testQueueUploadsOneAttachmentAtATimeAndResumesAfterAFailure() async throws {
        let core = FakeUploadCore()
        let uploads = queue(core)
        let first = try Self.prepared(uploads.files, kind: .image)
        let second = try Self.prepared(uploads.files, kind: .image)
        core.failOnce = "media_feed"
        uploads.add(first)
        uploads.add(second)
        XCTAssertEqual(uploads.state(first.id)?.phase, .waiting)
        XCTAssertTrue(uploads.busy)
        for _ in 0..<2000 where uploads.busy { try await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertEqual(uploads.state(first.id)?.phase, .failed)
        XCTAssertEqual(uploads.state(first.id)?.error, "transport_failed")
        XCTAssertEqual(uploads.state(second.id)?.phase, .uploaded)
        let handles = try await uploads.ready([first, second])
        XCTAssertEqual(handles, ["h1", "h2"])
        // The first failed at its feed size and resumed with the same handle; the second waited its turn.
        XCTAssertEqual(core.ops(), [
            "media_begin", "media_preview", "media_feed",
            "media_begin", "media_preview", "media_feed", "media_upload_part", "media_upload_part",
            "media_preview", "media_feed", "media_upload_part", "media_upload_part",
        ])
        XCTAssertEqual(uploads.state(first.id), MediaUploadState(phase: .uploaded, done: 3, total: 3))
        XCTAssertFalse(uploads.busy)
        uploads.consumed([first.id, second.id])
        XCTAssertNil(uploads.state(first.id))
        XCTAssertFalse(core.ops().contains("media_discard"))
    }

    func testRemovingAnAttachmentDiscardsItsHandle() async throws {
        let core = FakeUploadCore()
        core.holdParts = true
        let uploads = queue(core)
        let item = try Self.prepared(uploads.files, kind: .video)
        uploads.add(item)
        for _ in 0..<2000 where core.lock.withLock({ core.gate == nil }) { try await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertEqual(uploads.state(item.id)?.phase, .uploading)
        uploads.discard(item.id)
        XCTAssertNil(uploads.state(item.id))
        core.release()
        for _ in 0..<2000 where !core.ops().contains("media_discard") { try await Task.sleep(nanoseconds: 1_000_000) }
        let discarded = core.lock.withLock { core.calls.filter { $0.op == "media_discard" }.map(\.args) }
        XCTAssertEqual(discarded, [["handle": "h1"]])
        XCTAssertEqual(core.ops().filter { $0 == "media_upload_part" }.count, 1, "no more chunks after the removal")
    }

    func testSignedOutAndDiscardAll() async throws {
        let core = FakeUploadCore()
        let signedOut = queue(core, signedIn: false)
        signedOut.add(try Self.prepared(signedOut.files, kind: .image))
        XCTAssertTrue(signedOut.states.isEmpty, "nothing uploads without an account")

        let uploads = queue(core)
        let items = [try Self.prepared(uploads.files, kind: .image), try Self.prepared(uploads.files, kind: .image)]
        _ = try await uploads.ready(items)
        uploads.discardAll()
        XCTAssertTrue(uploads.states.isEmpty)
        for _ in 0..<2000 where core.ops().filter({ $0 == "media_discard" }).count < 2 { try await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertEqual(core.ops().filter { $0 == "media_discard" }.count, 2)
    }

    // MARK: Upload-time AI check (docs/specs/posting.md "AI labels"; web unit post-uploads-ai.spec.ts)

    private func settle(_ uploads: PostUploadQueue, _ id: String) async throws {
        for _ in 0..<2000 where uploads.ai(id) == .checking { try await Task.sleep(nanoseconds: 1_000_000) }
    }

    func testAiCheckStartsOnlyAfterTheUploadRunsOnceAndIsCached() async throws {
        let core = FakeUploadCore()
        let uploads = queue(core)
        let item = try Self.prepared(uploads.files, kind: .image)
        uploads.checkAi(item.id)
        XCTAssertNil(uploads.ai(item.id), "unknown items are not checked")
        uploads.add(item)
        uploads.checkAi(item.id)
        XCTAssertNil(uploads.ai(item.id), "not before the upload is complete")
        XCTAssertFalse(core.ops().contains("media_ai_check"))
        _ = try await uploads.ready([item])
        uploads.syncAi([item.id], publicDraft: true)
        XCTAssertEqual(uploads.ai(item.id), .checking)
        try await settle(uploads, item.id)
        XCTAssertEqual(uploads.ai(item.id), .done(ai: true))
        XCTAssertTrue(uploads.ai(item.id)?.labelled == true)
        uploads.checkAi(item.id)
        uploads.syncAi([item.id], publicDraft: true)
        try await Task.sleep(nanoseconds: 20_000_000)
        let checks = core.lock.withLock { core.calls.filter { $0.op == "media_ai_check" } }
        XCTAssertEqual(checks.count, 1, "never checked twice")
        XCTAssertEqual(checks.first?.args, ["handle": "h1"])
    }

    func testDeclaredAiNeedsNeitherAProviderCheckNorAnExportMarker() async throws {
        let core = FakeUploadCore()
        let uploads = queue(core)
        var item = try Self.prepared(uploads.files, kind: .image)
        item.aiProvenance = .iptc

        _ = try await uploads.ready([item], publicDraft: true)
        XCTAssertEqual(uploads.ai(item.id), .done(ai: true))
        XCTAssertFalse(core.ops().contains("media_ai_check"))
        let begins = core.lock.withLock { core.calls.filter { $0.op == "media_begin" } }
        XCTAssertEqual(begins.count, 1)
        XCTAssertEqual(begins.first?.args["ai_provenance"].text, "iptc")
        XCTAssertNil(begins.first?.args["ai"].bool)

        uploads.syncAi([item.id], publicDraft: false)
        XCTAssertNil(uploads.ai(item.id))
        uploads.syncAi([item.id], publicDraft: true)
        XCTAssertEqual(uploads.ai(item.id), .done(ai: true))
        XCTAssertFalse(core.ops().contains("media_ai_check"))
    }

    func testAPrivateDraftNeverChecksAndLeavingPublicDropsTheResult() async throws {
        let core = FakeUploadCore()
        let uploads = queue(core)
        let item = try Self.prepared(uploads.files, kind: .image)
        _ = try await uploads.ready([item])
        uploads.syncAi([item.id], publicDraft: false)
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertNil(uploads.ai(item.id))
        XCTAssertFalse(core.ops().contains("media_ai_check"), "Met and close-friends media are never checked")

        // A check still running when the draft becomes Met: its answer is dropped.
        core.holdAi = true
        uploads.syncAi([item.id], publicDraft: true)
        XCTAssertEqual(uploads.ai(item.id), .checking)
        for _ in 0..<2000 where core.lock.withLock({ core.aiGate == nil }) { try await Task.sleep(nanoseconds: 1_000_000) }
        uploads.syncAi([item.id], publicDraft: false)
        XCTAssertNil(uploads.ai(item.id))
        core.releaseAi()
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertNil(uploads.ai(item.id))

        // Everyone again: checked then.
        uploads.syncAi([item.id], publicDraft: true)
        try await settle(uploads, item.id)
        XCTAssertEqual(uploads.ai(item.id), .done(ai: true))
        uploads.syncAi([item.id], publicDraft: false)
        XCTAssertNil(uploads.ai(item.id), "switching to Met clears the label")
    }

    func testRemovingTheItemDropsItsPendingResult() async throws {
        let core = FakeUploadCore()
        let uploads = queue(core)
        let item = try Self.prepared(uploads.files, kind: .image)
        _ = try await uploads.ready([item])
        core.holdAi = true
        uploads.checkAi(item.id)
        for _ in 0..<2000 where core.lock.withLock({ core.aiGate == nil }) { try await Task.sleep(nanoseconds: 1_000_000) }
        uploads.discard(item.id)
        XCTAssertNil(uploads.ai(item.id))
        core.releaseAi()
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertNil(uploads.ai(item.id))
        XCTAssertTrue(uploads.aiChecks.isEmpty)
    }

    func testAFailedUnavailableOrSlowCheckShowsNothing() async throws {
        let core = FakeUploadCore()
        core.aiFails = true
        let uploads = queue(core)
        let item = try Self.prepared(uploads.files, kind: .image)
        _ = try await uploads.ready([item])
        uploads.checkAi(item.id)
        try await settle(uploads, item.id)
        XCTAssertEqual(uploads.ai(item.id), .failed)
        XCTAssertFalse(uploads.ai(item.id)?.labelled ?? true)

        let unavailable = FakeUploadCore()
        unavailable.aiAnswer = ["ai": .null]
        let other = queue(unavailable)
        let second = try Self.prepared(other.files, kind: .image)
        _ = try await other.ready([second])
        other.checkAi(second.id)
        try await settle(other, second.id)
        XCTAssertEqual(other.ai(second.id), .failed)

        let slow = FakeUploadCore()
        slow.holdAi = true
        let timed = queue(slow)
        timed.aiTimeout = 0.05
        let third = try Self.prepared(timed.files, kind: .image)
        _ = try await timed.ready([third])
        timed.checkAi(third.id)
        XCTAssertEqual(timed.ai(third.id), .checking)
        try await settle(timed, third.id)
        XCTAssertEqual(timed.ai(third.id), .failed, "a check slower than the timeout shows nothing")
        slow.aiAnswer = ["ai": .bool(true)]
        slow.releaseAi()
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertEqual(timed.ai(third.id), .failed, "a late answer is dropped")
        XCTAssertEqual(PostUploadQueue.aiCheckTimeout, 30)
    }

    func testChatMediaAreNeverChecked() async throws {
        let core = FakeUploadCore()
        let uploads = PostUploadQueue(files: PostDraftStore.temporary().files, core: { op, args, bytes in try await core.call(op, args, bytes) },
                                      canUpload: { true }, chat: "chat-1")
        let item = try Self.prepared(uploads.files, kind: .image)
        _ = try await uploads.ready([item])
        uploads.syncAi([item.id], publicDraft: true)
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertNil(uploads.ai(item.id))
        XCTAssertFalse(core.ops().contains("media_ai_check"))
    }

    /// Owner, 19 Dec 2026: nothing goes to the AI check while drafting, even with Everyone as the
    /// audience; a draft switched to Met before Post has sent nothing. Post with Everyone checks.
    func testDraftingNeverChecksOnlyPostingWithEveryoneDoes() async throws {
        let core = FakeUploadCore()
        let uploads = queue(core)
        let item = try Self.prepared(uploads.files, kind: .image)
        _ = try await uploads.ready([item])
        uploads.draftAudienceChanged([item.id], publicDraft: true)
        try await Task.sleep(nanoseconds: 20_000_000)
        uploads.draftAudienceChanged([item.id], publicDraft: false)
        _ = try await uploads.ready([item])
        XCTAssertFalse(core.ops().contains("media_ai_check"), "a Met post never sends its picture")
        _ = try await uploads.ready([item], publicDraft: true)
        XCTAssertEqual(core.ops().filter { $0 == "media_ai_check" }.count, 1)
    }

    // MARK: Drafts

    func testDraftRoundTripRestoresTextAudienceLocationAndMedia() throws {
        let store = PostDraftStore.temporary()
        defer { store.clear() }
        XCTAssertNil(store.load())
        let photo = try Self.prepared(store.files, kind: .image)
        let video = try Self.prepared(store.files, kind: .video)
        let draft = StoredPostDraft(text: "Half-written post about the picnic", audience: "public", locationChoice: "exact",
                                    exactSpot: GeoPoint(latitude: 52.52, longitude: 13.405), media: [photo, video],
                                    savedAt: Date(timeIntervalSince1970: 1_800_000_000))
        try store.save(draft)
        let reopened = PostDraftStore(directory: store.directory)
        XCTAssertEqual(reopened.load(), draft)
        XCTAssertEqual(try reopened.files.data(video, .keyframe(3)), Data("key3-\(video.id)".utf8))

        // A lost file drops only that attachment.
        try FileManager.default.removeItem(at: store.files.url(video, .poster))
        XCTAssertEqual(reopened.load()?.media, [photo])

        // Orphaned folders go at launch, the draft's stay.
        let orphan = try Self.prepared(store.files, kind: .image)
        store.pruneOrphans()
        XCTAssertFalse(store.files.exists(orphan, .full))
        XCTAssertTrue(store.files.exists(photo, .full))

        // An empty draft forgets the saved copy but leaves other composers' files alone.
        try store.save(StoredPostDraft(text: "", audience: "met"))
        XCTAssertNil(store.load())
        XCTAssertTrue(store.files.exists(photo, .full))
        store.remove([photo.id])
        XCTAssertFalse(store.files.exists(photo, .full))
        store.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.files.directory.path))
    }

    // MARK: Viewing

    func testLiveMediaLoadsThumbThenFeedAndTheFullSizeOnlyInTheViewer() {
        let photo = LivePostMedia(index: 0, mime: "image/jpeg", size: 1, preview: true, feed: true)
        XCTAssertEqual(LivePostMediaPlan.card(photo), [.thumb, .feed])
        XCTAssertEqual(LivePostMediaPlan.viewer(photo), [.full])
        let video = LivePostMedia(index: 0, mime: "video/mp4", size: 1, preview: true, feed: true, poster: true)
        XCTAssertEqual(LivePostMediaPlan.card(video), [.thumb, .feed])
        XCTAssertEqual(LivePostMediaPlan.viewer(video), [.poster, .full])
        let old = LivePostMedia(index: 0, mime: "image/png", size: 1, preview: false)
        XCTAssertEqual(LivePostMediaPlan.card(old), [.full], "posts from before the variants")
        XCTAssertEqual(LivePostMediaPlan.viewer(old), [])
        let thumbOnly = LivePostMedia(index: 0, mime: "image/jpeg", size: 1, preview: true)
        XCTAssertEqual(LivePostMediaPlan.card(thumbOnly), [.thumb])
        XCTAssertEqual(LivePosts.media(["media": [["index": 1, "mime": "video/mp4", "size": 9, "preview": true, "feed": true, "poster": true]]]),
                       [LivePostMedia(index: 1, mime: "video/mp4", size: 9, preview: true, feed: true, poster: true)])
    }
}

/// The live publish outcomes the composer reacts to (blocked, held) and the account's standing.
@MainActor
final class LivePublishTests: XCTestCase {
    var bridge: FakeBridge!

    override func setUp() async throws {
        bridge = FakeBridge()
    }

    func signedIn() async throws -> LiveSession {
        let defaults = UserDefaults(suiteName: "LivePublishTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        for _ in 0..<2000 where session.posts == nil { try await Task.sleep(nanoseconds: 1_000_000) }
        return session
    }

    func testRejectedPublicPostKeepsTheDraftAndUploadsItsMediaAgain() async throws {
        let session = try await signedIn()
        bridge.postResult = [
            "id": .null, "status": "blocked",
            "moderation": ["outcome": "blocked", "category": "threat", "violation": true, "reason": "The post threatens another person.",
                           "strikes": ["active_strikes": 1, "strikes": [], "public_posts_until": .null, "suspended_until": .null, "next": "public_pause"]],
        ]
        let photo = try PostComposerTests.prepared(session.uploads.files, kind: .image)
        let outcome = try await session.publishPost(text: "I know where you live.", audience: "public", location: nil, media: [photo])
        XCTAssertTrue(outcome.blocked)
        XCTAssertEqual(outcome.id, "")
        XCTAssertEqual(outcome.moderation?.category, "threat")
        XCTAssertEqual(outcome.moderation?.strikes?.activeStrikes, 1)
        XCTAssertEqual(outcome.moderation?.strikes?.next, "public_pause")
        XCTAssertNotNil(session.uploads.state(photo.id), "the draft's media upload again")
        let handles = try await session.uploads.ready([photo])
        XCTAssertEqual(handles, ["h2"])
    }

    /// A blocked post names what was flagged; the flagged image is never uploaded again, the
    /// others are (docs/specs/posting.md "Strikes").
    func testRejectedPostNamesFlaggedItemsAndNeverUploadsAFlaggedImageAgain() async throws {
        let session = try await signedIn()
        bridge.postResult = [
            "id": "rejected-1", "status": "blocked",
            "moderation": ["outcome": "block", "category": "violence", "reason": "It shows or glorifies graphic violence.",
                           "flagged": ["text": false, "media": [0]], "attempt": ["strike": false]],
        ]
        let flagged = try PostComposerTests.prepared(session.uploads.files, kind: .image)
        let fine = try PostComposerTests.prepared(session.uploads.files, kind: .image)
        let outcome = try await session.publishPost(text: "Evening sky.", audience: "public", location: nil, media: [flagged, fine])
        XCTAssertTrue(outcome.blocked)
        XCTAssertEqual(outcome.moderation?.flagged, ModerationFlagged(text: false, media: [0]))
        XCTAssertEqual(outcome.moderation?.attemptStrike, false)
        XCTAssertNil(session.uploads.state(flagged.id), "the flagged image is not sent again")
        XCTAssertNotNil(session.uploads.state(fine.id), "the other item uploads again")
        XCTAssertEqual(ComposerFlags.flaggedIndices(outcome.moderation, mediaCount: 2), [0])
        XCTAssertNil(ComposerFlags.flaggedText(outcome.moderation, text: "Evening sky.", mediaCount: 2))
    }

    func testModerationNoticesSeenSendsTheIds() async throws {
        let session = try await signedIn()
        try await session.moderationNoticesSeen(["n-1", "n-2"])
        let call = try XCTUnwrap(bridge.calls.last { $0.op == "moderation_notices_seen" })
        XCTAssertEqual(call.args["ids"], ["n-1", "n-2"])
    }

    func testHeldPostIsWaitingForReview() async throws {
        let session = try await signedIn()
        bridge.postResult = ["id": "p3", "status": "held"]
        let outcome = try await session.publishPost(text: "Hi", audience: "public", location: nil, media: [])
        XCTAssertTrue(outcome.held)
        XCTAssertEqual(outcome.toast, "Your post is waiting for review. Only you can see it until then.")
    }

    func testModerationStatusParsesTheStanding() async throws {
        let session = try await signedIn()
        bridge.moderation = ["active_strikes": 2, "strikes": [["category": "threat", "reason": "x", "created_at": "2026-11-20T10:00:00Z",
                                                               "expires_at": "2026-12-20T10:00:00Z"]],
                             "public_posts_until": "2026-12-04T10:00:00.000Z", "suspended_until": .null, "next": "suspension"]
        let standing = try await session.moderationStatus()
        XCTAssertEqual(standing?.activeStrikes, 2)
        XCTAssertEqual(standing?.strikes.first?.category, "threat")
        XCTAssertNotNil(standing?.publicPostsUntil)
        XCTAssertNil(standing?.suspendedUntil)
        XCTAssertEqual(standing?.next, "suspension")
        let now = LivePosts.date("2026-11-28T10:00:00Z")!
        XCTAssertEqual(standing?.publicPaused(now: now), true)
        XCTAssertEqual(standing?.suspended(now: now), false)
    }

}
