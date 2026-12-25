// Cross-posting through Buffer: parsing the core's answers and the copy, the same as the web
// (frontend/src/lib/crosspost.ts, CrosspostPicker.tsx `crosspostSummary`,
// frontend/tests/components/crosspost.spec.ts). Limits and sending are tested in Rust.
import XCTest
@testable import SocialHubKit

final class CrosspostTests: XCTestCase {
    func testMultipleBufferAccountsKeepChannelContext() throws {
        let json = Data("""
        {"connected":true,"accounts":[{"id":"personal","key_hint":"1234"},{"id":"studio","key_hint":"abcd"}],
         "channels":[{"id":"studio_mastodon","service":"mastodon","supported":true,"account_hint":"abcd"}]}
        """.utf8)
        let buffer = BufferConnection(try JSONDecoder().decode(JSONValue.self, from: json))
        XCTAssertEqual(buffer.accounts.map(\.id), ["personal", "studio"])
        let channel = try XCTUnwrap(buffer.choosable.first)
        XCTAssertEqual(Crosspost.channelNetwork(channel), "Mastodon · Buffer key ending abcd")
    }

    private let view: JSONValue = [
        "connected": true, "key_hint": "9b2c", "defaults": ["ch_mastodon", "ch_gone"], "mode": "queue",
        "channels": [
            ["id": "ch_mastodon", "organization_id": "org_1", "service": "mastodon", "name": "Ada on Mastodon", "supported": true],
            ["id": "ch_bluesky", "organization_id": "org_1", "service": "bluesky", "handle": "ada.example.org", "supported": true],
            ["id": "ch_ig", "organization_id": "org_1", "service": "instagram", "name": "ada.makes", "supported": true,
             "notification_only": true],
            ["id": "ch_pin", "organization_id": "org_1", "service": "pinterest", "name": "Ada’s boards", "supported": false],
            ["id": "ch_x", "organization_id": "org_1", "service": "twitter", "name": "ada", "supported": true, "disconnected": true],
        ],
    ]

    func testPastedKeysAreCleanedAndCheckedLikeTheCore() {
        XCTAssertEqual(Crosspost.cleanKey("  \"buf_synthetic_key_9b2c\"\n"), "buf_synthetic_key_9b2c")
        XCTAssertEqual(Crosspost.cleanKey("“buf_synthetic_key_9b2c”"), "buf_synthetic_key_9b2c")
        XCTAssertEqual(Crosspost.keyProblem("buf_synthetic_key_9b2c"), "")
        XCTAssertEqual(Crosspost.keyProblem(""), "")
        XCTAssertTrue(Crosspost.keyProblem("my key is buf_synthetic_key_9b2c").contains("spaces or line breaks"))
        XCTAssertTrue(Crosspost.keyProblem("buf_ké_1234567").contains("characters a key doesn’t use"))
        XCTAssertTrue(Crosspost.keyProblem("short").contains("too short"))
        XCTAssertTrue(Crosspost.keyProblem(String(repeating: "a", count: 513)).contains("too long"))
    }

    func testGlobalDeliverySettingDefaultsToImmediate() {
        XCTAssertEqual(BufferConnection(["connected": true]).mode, .now)
        XCTAssertEqual(Crosspost.modeLabel(.now), "Post immediately")
        XCTAssertEqual(Crosspost.modeLabel(.queue), "Add to Buffer queue")
    }

    func testTheConnectionNeverCarriesTheKeyAndSplitsChannels() {
        let connection = BufferConnection(view)
        XCTAssertTrue(connection.connected)
        XCTAssertEqual(connection.keyHint, "9b2c")
        XCTAssertEqual(connection.mode, .queue)
        XCTAssertEqual(connection.choosable.map(\.id), ["ch_mastodon", "ch_bluesky", "ch_ig"])
        XCTAssertEqual(connection.other.map(\.id), ["ch_pin", "ch_x"])
        XCTAssertEqual(connection.usableDefaults, ["ch_mastodon"])
        XCTAssertEqual(connection.channels[1].displayName, "ada.example.org")
        XCTAssertEqual(Crosspost.channelDetail(connection.channels[2]), "Instagram · reminder in the Buffer app")
        XCTAssertEqual(Crosspost.channelDetail(connection.channels[3]), "Pinterest · not supported yet")
        XCTAssertEqual(Crosspost.channelDetail(connection.channels[4]), "X · disconnected in Buffer")
        XCTAssertEqual(Crosspost.badge("twitter"), "X")
        XCTAssertEqual(Crosspost.badge("linkedin"), "L")
        XCTAssertFalse(BufferConnection(["connected": false]).connected)
    }

    func testSummaryAndCountSkipChannelsAPlatformWouldRefuse() {
        let channels = BufferConnection(view).channels
        let problems = CrosspostProblem.parse([
            "ch_bluesky": [["level": "block", "text": "Bluesky allows 300 characters; this post has 353."]],
            "ch_mastodon": [["level": "warn", "text": "Buffer queue is paused."]],
        ])
        XCTAssertEqual(problems["ch_bluesky"], [CrosspostProblem(blocks: true, text: "Bluesky allows 300 characters; this post has 353.")])
        let selected = ["ch_mastodon", "ch_bluesky", "ch_ig"]
        XCTAssertEqual(Crosspost.targets(selected, problems: problems), ["ch_mastodon", "ch_ig"])
        XCTAssertEqual(Crosspost.summary(channels: channels, selected: selected, problems: problems, mode: .queue),
                       "Also posting to Mastodon, Instagram via Buffer (queue). 1 channel will be skipped: see Also post to.")
        XCTAssertEqual(Crosspost.summary(channels: channels, selected: ["ch_mastodon"], problems: [:], mode: .now),
                       "Also posting to Mastodon via Buffer.")
        XCTAssertEqual(Crosspost.summary(channels: channels, selected: [], problems: [:], mode: .now), "")
        XCTAssertEqual(Crosspost.buttonAccessibility(2), "Also post to: 2 Buffer channels")
        XCTAssertEqual(Crosspost.buttonAccessibility(1), "Also post to: 1 Buffer channel")
        XCTAssertEqual(Crosspost.buttonAccessibility(0), "Also post to…")
        XCTAssertEqual(Crosspost.toggled(["a"], "b", on: true), ["a", "b"])
        XCTAssertEqual(Crosspost.toggled(["a", "b"], "a", on: false), ["b"])
        XCTAssertEqual(Crosspost.toggled((0..<10).map(String.init), "x", on: true).count, Crosspost.maxTargets)
    }

    func testAttachmentTurnsOffOneChannelWhileTextConstrainsTheOthers() {
        let channels = BufferConnection(view).channels
        let selected = ["ch_mastodon", "ch_bluesky"]
        let problems = CrosspostProblem.parse([
            "ch_mastodon": [["level": "block", "text": "allows up to 99 MB per video", "attachment": 0]],
            "ch_bluesky": [["level": "block", "text": "Bluesky allows 300 characters.", "constraint": "text"]],
        ])
        XCTAssertEqual(Crosspost.targets(selected, problems: problems), ["ch_bluesky"])
        XCTAssertEqual(Crosspost.textIssue(selected, problems: problems)?.text, "Bluesky allows 300 characters.")
        let video = PreparedPostMedia(kind: .video, fileExtension: "mp4", width: 720, height: 1280)
        XCTAssertEqual(Crosspost.attachmentNotes(channels: channels, selected: selected, problems: problems, media: [video]),
                       ["Mastodon turned off: allows up to 99 MB per video. Remove the video to post there too."])
    }

    func testResultsAndTheirWords() {
        let result = CrosspostResult([
            "crossposts": [
                ["channel_id": "ch_mastodon", "service": "mastodon", "label": "Mastodon · Ada", "mode": "now", "status": "sent",
                 "url": "https://example.social/@ada/1"],
                ["channel_id": "ch_bluesky", "service": "bluesky", "label": "Bluesky · ada", "mode": "queue", "status": "queued",
                 "due_at": "2026-12-06T09:00:00Z"],
                ["channel_id": "ch_li", "service": "linkedin", "label": "LinkedIn · Ada", "mode": "now", "status": "failed",
                 "message": "LinkedIn posts cannot exceed 3000 characters.", "url": "javascript:alert(1)"],
            ],
        ])
        XCTAssertFalse(result.waiting)
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(result.rows.map { Crosspost.statusText($0, timeZone: utc) }, [
            nil, "In your Buffer queue for 6 Dec, 09:00",
            "Failed: LinkedIn posts cannot exceed 3000 characters.",
        ])
        XCTAssertEqual(result.rows[0].url, "https://example.social/@ada/1")
        XCTAssertNil(result.rows[2].url, "only https links are opened")
        XCTAssertEqual(Crosspost.sentMessage(result, mode: .now), "Buffer: 1 of 3 channels failed. See your post to retry.")
        let ok = CrosspostResult(rows: [result.rows[0], result.rows[1]])
        XCTAssertEqual(Crosspost.sentMessage(ok, mode: .queue), "Added to your Buffer queue for 2 channels.")
        XCTAssertEqual(Crosspost.sentMessage(CrosspostResult(rows: [result.rows[0]]), mode: .now), "Sent to Buffer for 1 channel.")
        XCTAssertEqual(Crosspost.sentMessage(CrosspostResult(["waiting": true, "crossposts": []]), mode: .now),
                       "Your post will be cross-posted once it’s published.")
        let pending = CrosspostRow(channelId: "c", service: "threads", label: "Threads · Ada", status: .pending)
        XCTAssertEqual(Crosspost.statusText(pending), "Waiting until your post is published")
    }

    /// Buffer didn't confirm: "checking" with the reason, never "failed" (retry shows only on failed rows).
    func testAnUnconfirmedResultIsCheckingAndNotFailed() throws {
        let result = CrosspostResult(["crossposts": [
            ["channel_id": "c", "service": "mastodon", "label": "Mastodon · Ada", "mode": "now", "status": "sending",
             "checking": true, "message": "Buffer took too long to answer."],
            ["channel_id": "d", "service": "bluesky", "label": "Bluesky · ada", "mode": "now", "status": "sending", "checking": false],
        ]])
        XCTAssertEqual(result.rows.map(\.status), [.sending, .sending])
        XCTAssertEqual(result.rows.map { Crosspost.statusText($0) },
                       ["Checking whether it was posted… Buffer took too long to answer.", "Sending…"])
        XCTAssertEqual(Crosspost.sentMessage(result, mode: .now),
                       "Buffer didn’t confirm every channel. SocialHub is checking; see your post for the result.")
        XCTAssertEqual(Crosspost.sentMessage(CrosspostResult(rows: [result.rows[1]]), mode: .now),
                       "Some channels are still waiting. See your post for the results.")
        // Rows cached before this field existed still decode.
        let old = #"{"channelId":"c","service":"mastodon","label":"x","mode":"now","status":"sent"}"#
        XCTAssertNil(try JSONDecoder().decode(CrosspostRow.self, from: Data(old.utf8)).checking)
    }

    func testDetailsAccountAndPermalink() {
        let published = CrosspostRow(channelId: "ch", service: "mastodon", label: "Mastodon · @ada@example.social",
                                     status: .sent, url: "https://example.social/@ada/1")
        XCTAssertEqual(Crosspost.accountLabel(published), "@ada@example.social")
        XCTAssertEqual(Crosspost.postPermalink(published.url)?.absoluteString, "https://example.social/@ada/1")
        var legacy = published
        legacy.label = "Mastodon · Ada Example"
        XCTAssertEqual(Crosspost.accountLabel(legacy), "Ada Example")
        legacy.label = "mastodon"
        XCTAssertNil(Crosspost.accountLabel(legacy))
        for unsafe in ["javascript:alert(1)", "https://", "https://user@example.com/post"] {
            XCTAssertNil(Crosspost.postPermalink(unsafe))
        }
    }

    func testErrorsBecomeSentences() {
        XCTAssertEqual(Crosspost.errorText("422: buffer_key_invalid"), "Buffer didn’t accept this API key. Check that you copied the whole key.")
        XCTAssertEqual(Crosspost.errorText("422: buffer_key_scope"), "This key lacks a permission. Create a key with the posts, assets and account permissions.")
        XCTAssertEqual(Crosspost.errorText("409: crosspost_public_only"), "Only public posts can be sent to Buffer.")
        XCTAssertEqual(Crosspost.errorText("500: boom"), "Couldn’t reach Buffer. Try again.")
    }

    func testOwnLivePostsCarryTheirResults() throws {
        let row = CrosspostRow(channelId: "c1", service: "mastodon", label: "Mastodon · Ada", status: .sent)
        var post = Post(id: "p1", authorId: "me", text: "Hi", time: "now", audience: "public", image: nil, imageAlt: nil,
                        video: nil, mediaLayout: nil, ai: nil, liked: false, likes: 0, comments: [], location: nil)
        post.crossposts = [row]
        let decoded = try JSONDecoder().decode(Post.self, from: JSONEncoder().encode(post))
        XCTAssertEqual(decoded.crossposts, [row])
    }
}
