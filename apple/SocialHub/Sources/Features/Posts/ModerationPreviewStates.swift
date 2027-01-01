// i18n-ignore-file: moderation preview fixtures (demo post content and server stand-in reasons)
// UI tests only (`-SHUITest -SHModerationPreview <variant>`): the posts the web moderation flows
// seed (frontend/tests/flows/moderation.spec.ts) and the PostCard preview states
// (PostCard.preview.ts `editedPaid`, `ownRemoved`, `ownPaidQuestion`), so the report sheet, Edit
// post, comments, statements of reasons and paid partnership can be driven and captured in the
// fixture demo:
// - `flows`: a public spam post by Lena (`seed-spam`) and your own public post with two comments,
//   Lena's link (she has met you) and Rowan's (he hasn't) (`seed-own`, the pinned latest own post);
// - `removed`: your own met post removed after a report, with its statement of reasons, and three
//   demo strikes, so the composer shows the suspended-pending-review notice (no strike details);
// - `notice`: your own met post hidden after a report, its strike (source report) and an unseen
//   notice, so the "Moderation" banner shows and opens the post pinned on your profile
//   (web moderation.spec.ts "a hidden-post notice opens the own profile …");
// - `status`, `statusPaused`: Settings → Moderation status with one strike from a report (and a
//   second from three stopped posts, public posting paused) and a seen notice
//   (web ModerationStatus.preview.ts default, `paused`);
// - `card`: Lena's drawing post edited (30 Nov 2026, 09:12 UTC) with the Paid partnership label,
//   and your own public post waiting for "Is this a paid partnership or ad?".
//
// Web counterparts: frontend/tests/flows/moderation.spec.ts (seed), PostCard.preview.ts,
// ModerationStatus.preview.ts
import Foundation
import SocialHubKit

extension AppModel {
    func moderationPreviewEditRejection(_ id: String) -> CoreError? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-SHUITest"), let flag = arguments.firstIndex(of: "-SHModerationPreview"),
              arguments.indices.contains(flag + 1), arguments[flag + 1] == id else { return nil }
        switch id {
        case "expired": return CoreError("post_edit_window_expired")
        case "engagementLocked": return CoreError("post_edit_engagement_locked")
        case "meaningChanged": return CoreError("post_edit_changes_meaning")
        default: return nil
        }
    }

    func applyModerationPreview(_ variant: String) {
        let now = Date()
        let me = state.me.id
        guard let template = state.posts.first(where: { $0.authorId != me && $0.image == nil && $0.video == nil }) ?? state.posts.first
        else { return }
        func post(_ id: String, author: String, audience: String, text: String, comments: [Comment] = []) -> Post {
            var copy = template
            copy.id = id
            copy.authorId = author
            copy.audience = audience
            copy.text = text
            copy.time = "Just now"
            copy.createdAt = now
            copy.image = nil
            copy.imageAlt = nil
            copy.video = nil
            copy.mediaLayout = nil
            copy.attachments = nil
            copy.ai = nil
            copy.aiMedia = nil
            copy.likes = 0
            copy.liked = false
            copy.location = nil
            copy.comments = comments
            copy.status = nil
            copy.moderationReason = nil
            return copy
        }
        switch variant {
        case "expired", "engagementLocked", "meaningChanged":
            let isPublic = variant == "meaningChanged"
            var editing = post(variant, author: me, audience: isPublic ? "public" : "met", text: "Meet for tea on Saturday.")
            editing.location = isPublic
                ? PostLocation(precision: "city", label: "Porto", latitude: 41.15, longitude: -8.61)
                : PostLocation(precision: "city", label: "Berlin", latitude: 52.52, longitude: 13.41)
            state.posts.insert(editing, at: 0)
        case "expiredReceipt":
            let reported = post("seed-expired-report", author: "rowan", audience: "public", text: "The bike path along the canal is open again.")
            state.posts.insert(reported, at: 0)
            var store = DemoModerationStore()
            _ = store.report(id: reported.id, text: reported.text, revision: reported.revision, category: .harassment, reportId: "")
            store.answers["seed-expired-report:0"]?.reportedAt = SharedFormatters.parseISO("2026-04-15T12:15:00Z")
            demoModeration = store
        case "flows":
            let spam = post("seed-spam", author: "lena", audience: "public", text: "Limited offer: buy now and get free followers today.")
            let own = post("seed-own", author: me, audience: "public", text: "Sardines with lemon tonight.", comments: [
                Comment(id: "c-lena", author: "Lena", text: "Lemon zest helps, see https://example.org/zest", authorId: "lena"),
                Comment(id: "c-rowan", author: "Rowan", text: "My recipe: example.org/toast", authorId: "rowan", metAuthor: false),
            ])
            state.posts.insert(contentsOf: [own, spam], at: 0)
        case "removed":
            var removed = post("seed-removed", author: me, audience: "met", text: "A post someone reported.")
            removed.status = PostStatus.restricted.rawValue
            removed.moderationReason = "It looks like harassment or bullying of a person."
            removed.statement = DemoModeration.statement("removed", category: "harassment",
                                                         reason: "It looks like harassment or bullying of a person.", postId: "seed-removed")
            state.posts.insert(removed, at: 0)
            var store = DemoModerationStore()
            let day = DemoModerationStore.day
            store.strikes = (0..<3).map { index in
                ModerationStrike(id: "s\(index)", postId: "p\(index)", category: "spam", reason: "It looks like ad spam.",
                                 createdAt: now.addingTimeInterval(-Double(index) * day),
                                 expiresAt: now.addingTimeInterval(Double(30 - index) * day))
            }
            demoModeration = store
        case "notice":
            var hidden = post("seed-hidden", author: me, audience: "met", text: "A post someone reported.")
            hidden.createdAt = now.addingTimeInterval(-3 * DemoModerationStore.day)
            hidden.status = PostStatus.restricted.rawValue
            hidden.moderationReason = "It looks like ad spam, or self-promotion in a comment."
            hidden.statement = DemoModeration.statement("removed", category: "spam",
                                                        reason: "It looks like ad spam, or self-promotion in a comment.", postId: "seed-hidden")
            state.posts.insert(hidden, at: 0)
            var store = DemoModerationStore()
            store.hiddenByReport(postId: "seed-hidden", category: "spam", reason: "It looks like ad spam.",
                                 now: now.addingTimeInterval(-DemoModerationStore.day), noticeId: "n-1")
            demoModeration = store
        case "status", "statusPaused":
            let day = DemoModerationStore.day
            let harassment = "It looks like harassment or bullying of a person."
            let spam = "It looks like ad spam, or self-promotion in a comment."
            var store = DemoModerationStore()
            store.strikes = [
                ModerationStrike(id: "strike-report", postId: "post-reported", category: "harassment", reason: harassment,
                                 createdAt: now.addingTimeInterval(-2 * day), expiresAt: now.addingTimeInterval(28 * day),
                                 statement: DemoModeration.statement("strike", category: "harassment", reason: harassment, postId: "post-reported"),
                                 source: "report"),
                ModerationStrike(id: "strike-attempts", postId: "post-stopped", category: "spam", reason: spam,
                                 createdAt: now.addingTimeInterval(-day), expiresAt: now.addingTimeInterval(29 * day),
                                 statement: DemoModeration.statement("strike", category: "spam", reason: spam, postId: "post-stopped"),
                                 source: "attempt", attemptsCounted: 3),
            ].prefix(variant == "status" ? 1 : 2).map { $0 }
            store.notices = [ModerationNotice(id: "notice-1", postId: "post-reported", category: "harassment", reason: harassment,
                                              createdAt: now.addingTimeInterval(-2 * day), seen: true,
                                              link: "/profile/own/posts/post-reported?notice=notice-1#posts")]
            demoModeration = store
        // Frozen for a stopped threat (web ModerationStatus.preview.ts `frozen`).
        case "statusFrozen":
            var store = DemoModerationStore()
            store.attempt(postId: "post-threat", category: "threat", reason: "It looks like a threat of violence.", now: now)
            demoModeration = store
        case "previousVersions", "guestHistory", "sharedHistory":
            let publicReader = variant == "guestHistory"
            let author = publicReader ? PublicPreviewAPI.authorPrefix + "lena" : "lena"
            var edited = post("seed-edit-history", author: author, audience: publicReader ? "public" : "met", text: "Meet for tea on Saturday at noon.")
            edited.revision = 2
            edited.editedAt = SharedFormatters.parseISO("2026-11-30T09:12:00Z")
            edited.previousVersions = [
                PostEditVersion(revision: 1, createdAt: SharedFormatters.parseISO("2026-11-30T09:04:00Z") ?? now,
                                text: "Meet for tea on Saturday around noon.", place: "Kiez Café"),
                PostEditVersion(revision: 0, createdAt: SharedFormatters.parseISO("2026-11-30T08:51:00Z") ?? now,
                                text: "Meet for tea on Saturday."),
            ]
            if variant == "sharedHistory" { edited.sharedByLink = true }
            state.posts.insert(edited, at: 0)
            if variant == "sharedHistory" {
                openSharedLink(ShareLinkTarget(token: ShareLinks.demoToken(postId: edited.id), key: ShareLinks.demoKey))
            }
        case "card":
            if let index = state.posts.firstIndex(where: { $0.id == "drawing" }) {
                state.posts[index].editedAt = SharedFormatters.parseISO("2026-11-30T09:12:00Z")
                state.posts[index].revision = 1
                state.posts[index].paidPartnership = true
            }
            var waiting = post("seed-paid", author: me, audience: "public",
                               text: "Sponsored by Lakeside Coffee: use my code LAKE10 for a free refill.")
            waiting.status = PostStatus.awaitingPaidAnswer.rawValue
            state.posts.insert(waiting, at: 0)
        default:
            break
        }
    }
}
