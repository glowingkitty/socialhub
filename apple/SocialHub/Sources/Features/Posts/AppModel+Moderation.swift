// Moderation actions on the app model (docs/specs/posting.md "Strikes", "Reports", "Editing",
// "Comments", "Paid partnership"): reports with an immediate answer and the follow-ups (hide,
// block, human review), editing a post, comments (send with the public check, delete), appeals,
// the paid partnership label and answer, the account's standing, hidden-post notices (an in-app
// banner once, a local notification while the app is in the background, the notice links), and
// blocked people. Rejected attempts give a strike only when repeated (three within 7 days) or for
// a threat of violence (Kit `DemoModerationStore.attempt`, like strikes.rs). Signed in
// they go through the shared Rust core (Kit LiveModeration.swift, LivePosts.swift); the fixture
// demo uses the same flows with the local stand-in for the check (Kit `DemoModeration`, answers
// and strikes kept in UserDefaults like the web's localStorage).
//
// Web counterparts: frontend/src/lib/backend/fixtures.ts (reportPost, requestHumanReview, hide,
// edit, reply, deleteComment, appeal, setPaidPartnership, moderation, noticesSeen),
// frontend/src/lib/backend/real.ts (the same on the core), frontend/src/lib/demo-moderation.ts,
// frontend/src/lib/moderation-notices.ts, frontend/static/reminder-sw.js (moderation push), frontend/src/lib/blocks.ts,
// frontend/src/lib/components/PostCard.tsx (togglePaid, answerPaid)
import Foundation
import SocialHubKit
import UserNotifications

/// The comment whose options menu is open.
struct CommentMenuTarget: Equatable {
    let postId: String
    let comment: Comment
}

extension AppModel {
    // MARK: Live or demo

    /// The post (or the post a comment is under) lives on the core.
    func moderatesLive(_ postId: String) -> Bool { livePostsActive && postById(postId)?.live == true }

    /// The demo's answers and strikes on this device (web localStorage `socialhub-demo-moderation-v1`).
    var demoModeration: DemoModerationStore {
        get {
            guard let data = UserDefaults.standard.data(forKey: DemoModeration.storageKey),
                  let store = try? JSONDecoder().decode(DemoModerationStore.self, from: data) else { return DemoModerationStore() }
            return store
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: DemoModeration.storageKey) }
        }
    }

    private func demoCheckDelay() async {
        try? await Task.sleep(for: DemoModeration.checkDelay)
    }

    /// Strikes and restrictions: the account's from the server, or the demo's on this device.
    func moderationStanding() async -> ModerationStanding? {
        if livePostsActive, let live = guest.live { return (try? await live.moderationStatus()) ?? nil }
        return demoModeration.standing()
    }

    /// The standing, throwing when the server can't be reached (Settings → Moderation status says so).
    func loadModerationStanding() async throws -> ModerationStanding? {
        if livePostsActive, let live = guest.live { return try await live.moderationStatus() }
        return demoModeration.standing()
    }

    // MARK: Hidden-post notices

    /// Marks hidden-post notices as seen (`moderation_notices_seen`; the demo's on this device).
    func noticesSeen(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        announcedNotices.formUnion(ids)
        if livePostsActive, let live = guest.live {
            try? await live.moderationNoticesSeen(ids)
            return
        }
        var store = demoModeration
        store.noticesSeen(ids)
        demoModeration = store
    }

    /// Looks for unseen notices (at launch, on sign-in and whenever the app becomes active): each
    /// shows one "Moderation" banner; while the app is in the background, a local notification
    /// instead (the allowed native equivalent of the web push). Never names who reported it.
    func checkModerationNotices(background: Bool = false) async {
        guard let standing = await moderationStanding() else { return }
        for notice in ModerationCopy.toAnnounce(standing, announced: announcedNotices) {
            announcedNotices.insert(notice.id)
            if background {
                ModerationNotifications.post(notice)
            } else {
                guest.push(InAppBanner.moderation(notice))
            }
        }
    }

    /// A notice link: the own profile's Posts tab with the post pinned, or Moderation status.
    func openModerationLink(_ link: String, notice: String? = nil) {
        if let notice { Task { await noticesSeen([notice]) } }
        switch ModerationLink(link) {
        case .ownPost(let id, let fromNotice)?:
            overlay = .none
            if !AppSection.tabs.contains(section) { select(.posts) }
            openOwnPost(OwnPostDestination(id: id, comments: false, notice: fromNotice ?? notice))
        case .status?, nil:
            openModerationStatus()
        }
    }

    /// Settings → Account and profile → Moderation status.
    func openModerationStatus() {
        moderationStatusPending = true
        overlay = .menu
    }

    // MARK: Reports

    /// Reports a post (`parent` nil) or a comment under `parent` by category and returns the answer.
    func reportAs(_ id: String, parent: String?, text: String, revision: Int?, category: ReportCategory) async throws -> ReportAnswer {
        if moderatesLive(parent ?? id), let live = guest.live {
            return try await live.reportPost(id, category: category, hide: false)
        }
        await demoCheckDelay()
        var store = demoModeration
        let answer = store.report(id: id, text: text, revision: revision, category: category)
        demoModeration = store
        return answer
    }

    func postReportReceipt(_ post: Post) async throws -> ReportAnswer? {
        if moderatesLive(post.id), let live = guest.live { return try await live.postReportReceipt(post.id) }
        return demoModeration.receipt(id: post.id, revision: post.revision)
    }

    func requestHumanReview(_ reportId: String, postId: String) async throws {
        if moderatesLive(postId), let live = guest.live {
            try await live.requestHumanReview(reportId)
            return
        }
        var store = demoModeration
        store.humanReview(reportId)
        demoModeration = store
    }

    /// "Hide this post": the server hides it for this account (the stored answer, no new check);
    /// the card leaves the list when the sheet closes.
    func hideReported(_ id: String, parent: String?) async throws {
        if moderatesLive(parent ?? id), let live = guest.live { try await live.hideReported(id) }
    }

    /// The sheet closed: block the author if asked, and drop what is gone from this account's lists.
    func finishReport(_ id: String, parent: String?, gone: Bool, block authorId: String?) {
        if let authorId { blockPerson(authorId) }
        guard gone else { return }
        if let parent {
            goneComments.insert(id)
            if let index = state.posts.firstIndex(where: { $0.id == parent }) { state.posts[index].comments.removeAll { $0.id == id } }
        } else {
            state.posts.removeAll { $0.id == id }
            for key in authorPosts.keys { authorPosts[key]?.removeAll { $0.id == id } }
            referencedPosts[id] = nil
            guest.live?.forgetPost(id)
        }
    }

    // MARK: Blocked people

    nonisolated static func storedBlockedPeople() -> [String] {
        UserDefaults.standard.stringArray(forKey: BlockedPeople.storageKey) ?? []
    }

    func isBlocked(_ personId: String?) -> Bool {
        guard let personId, !personId.isEmpty else { return false }
        return blockedPeople.contains(personId)
    }

    /// Their posts and comments are no longer shown on this account's devices; they aren't told.
    func blockPerson(_ personId: String) {
        guard !isBlocked(personId) else { return }
        blockedPeople = BlockedPeople.adding(personId, to: blockedPeople)
        UserDefaults.standard.set(blockedPeople, forKey: BlockedPeople.storageKey)
        guard let live = guest.live, live.isSignedIn else { return }
        // The synced private setting (web blocks.ts); the server accepts it once the core's
        // preference keys include it, until then this device keeps the list.
        let list = BlockedPeople.preference(blockedPeople)
        Task { try? await live.setPreference(BlockedPeople.preferenceKey, list) }
    }

    /// After signing in: the account's synced list joins this device's (web `syncBlocks`).
    func syncBlocks() async {
        guard let live = guest.live, live.isSignedIn,
              let preferences = try? await live.loadPreferences(),
              let merged = BlockedPeople.merged(blockedPeople, synced: preferences) else { return }
        if merged != blockedPeople { blockedPeople = merged }
        UserDefaults.standard.set(merged, forKey: BlockedPeople.storageKey)
    }

    /// Posts without blocked people's (web PostsPage / ProfilePosts `isBlocked`).
    func withoutBlocked(_ posts: [Post]) -> [Post] {
        blockedPeople.isEmpty ? posts : posts.filter { !isBlocked($0.authorId) }
    }

    // MARK: Editing

    func postEditHistory(_ post: Post) async throws -> [PostEditVersion] {
        if let live = guest.live, post.live == true || PublicPreviewAPI.isPublicAuthor(post.authorId) {
            return try await live.postEditHistory(post.id)
        }
        return post.previousVersions ?? []
    }

    /// Edits one's post: text and place (`location` nil: unchanged; `.some(nil)` removes it). A
    /// public edit is checked first; blocked, it keeps the previous version (a rejected attempt).
    func editPost(_ id: String, text: String?, location: PostLocation??) async throws -> EditResult {
        if moderatesLive(id), let live = guest.live {
            let result = try await live.editPost(id, text: text, location: location)
            mirrorLive()
            if !result.applied { standingRevision += 1 }
            if result.applied { notify(EditCopy.updated) }
            return result
        }
        if let rejection = moderationPreviewEditRejection(id) { throw rejection }
        guard let post = postById(id) else { throw CoreError("not_found") }
        let next = text ?? post.text
        if post.audience == "public" {
            await demoCheckDelay()
            let check = DemoModeration.check(next)
            if check.breaks {
                // Never shown: the previous version stays, with the statement of reasons. A rejected
                // attempt counts only when repeated (or a threat).
                var store = demoModeration
                store.attempt(postId: id, category: check.category, reason: check.reason)
                demoModeration = store
                standingRevision += 1
                return EditResult(status: "blocked", applied: false, revision: post.revision ?? 0,
                                  statement: DemoModeration.statement("not_published", category: check.category, reason: check.reason, postId: id))
            }
        }
        guard let index = state.posts.firstIndex(where: { $0.id == id }) else { throw CoreError("not_found") }
        let archived = PostEditVersion(revision: post.revision ?? 0, createdAt: post.editedAt ?? post.createdAt ?? Date(),
                                       text: post.text, place: post.location?.label)
        state.posts[index].previousVersions = [archived] + (post.previousVersions ?? [])
        state.posts[index].text = next
        if let location { state.posts[index].location = location }
        state.posts[index].revision = (post.revision ?? 0) + 1
        state.posts[index].editedAt = Date()
        notify(EditCopy.updated)
        return EditResult(status: "published", applied: true, revision: state.posts[index].revision)
    }

    // MARK: Appeals

    /// Appeals a removal or strike of one's post or comment; a person reviews it.
    func appealPost(_ id: String) async throws {
        if livePostsActive, let live = guest.live {
            let status = try await live.appealPost(id)
            updatePost(id) { $0.appeal = PostAppeal(status: status) }
            standingRevision += 1
            return
        }
        var store = demoModeration
        store.appeal(postId: id)
        demoModeration = store
        updatePost(id) { $0.appeal = PostAppeal(status: "pending") }
        standingRevision += 1
    }

    private func updatePost(_ id: String, _ change: (inout Post) -> Void) {
        if let index = state.posts.firstIndex(where: { $0.id == id }) { change(&state.posts[index]) }
        for key in authorPosts.keys {
            if let index = authorPosts[key]?.firstIndex(where: { $0.id == id }) { change(&authorPosts[key]![index]) }
        }
    }

    func toggleProfilePin(_ id: String) {
        guard let post = postById(id), isOwnPost(post) else { return }
        let pinned = post.profilePinnedAt == nil
        Task { @MainActor in
            do {
                let timestamp: Date?
                if moderatesLive(id), let live = guest.live {
                    timestamp = try await live.setProfilePin(id, pinned: pinned)
                } else {
                    timestamp = pinned ? Date() : nil
                }
                updatePost(id) { $0.profilePinnedAt = timestamp }
                notify(timestamp == nil ? "Unpinned from your profile." : "Pinned to your profile.")
            } catch {
                notify("Couldn’t update your profile pin. Try again.")
            }
        }
    }

    // MARK: Paid partnership

    /// Sets or clears the label; returns the post's status (a waiting post is published or held).
    @discardableResult
    func setPaidPartnership(_ id: String, paid: Bool) async throws -> String? {
        if moderatesLive(id), let live = guest.live {
            let status = try await live.setPaidPartnership(id, paid: paid)
            mirrorLive()
            updatePost(id) { $0.paidPartnership = paid ? true : nil }
            return status
        }
        updatePost(id) { $0.paidPartnership = paid ? true : nil }
        return "published"
    }

    /// The post menu's "Mark as paid partnership" / "Remove paid partnership label".
    func togglePaidPartnership(_ id: String) {
        let next = postById(id)?.paidPartnership != true
        Task { @MainActor in
            do {
                try await setPaidPartnership(id, paid: next)
                notify(next ? PaidPartnershipCopy.marked : PaidPartnershipCopy.removed)
            } catch {
                notify(PaidPartnershipCopy.changeFailed)
            }
        }
    }

    /// The answer a post waiting on "Is this a paid partnership or ad?" needs; then it is published.
    func answerPaidQuestion(_ id: String, paid: Bool) async {
        do {
            let status = try await setPaidPartnership(id, paid: paid)
            let waiting = status.flatMap { $0 == "published" ? nil : PostStatus.unpublished($0)?.rawValue }
            updatePost(id) { $0.status = waiting }
            notify(status == "held" ? PaidPartnershipCopy.heldThanks : PaidPartnershipCopy.shared)
        } catch {
            notify(PaidPartnershipCopy.answerFailed)
        }
    }

    // MARK: Comments

    /// Sends a comment. Public posts: the comment is checked before it appears (demo: stricter spam
    /// rules, no self-promotion); a stopped one comes back `blocked` with its statement.
    func sendComment(_ postId: String, text: String) async throws -> ReplyResult {
        let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000))
        guard let post = postById(postId) else { throw CoreError("not_found") }
        if moderatesLive(postId), let live = guest.live {
            let result = try await live.reply(to: postId, audience: post.audience, text: clean)
            if result.status == "blocked" { standingRevision += 1 }
            return result
        }
        let comment = Comment(id: UUID().uuidString, author: state.me.name, text: clean, authorId: state.me.id)
        if post.audience == "public" {
            await demoCheckDelay()
            let check = DemoModeration.check(clean, context: .comment)
            if check.breaks {
                var store = demoModeration
                store.attempt(postId: comment.id, category: check.category, reason: check.reason)
                demoModeration = store
                standingRevision += 1
                return ReplyResult(id: comment.id, status: "blocked",
                                   statement: DemoModeration.statement("not_published", category: check.category, reason: check.reason, postId: comment.id))
            }
        }
        if let index = state.posts.firstIndex(where: { $0.id == postId }) { state.posts[index].comments.append(comment) }
        return ReplyResult(id: comment.id, status: "published")
    }

    /// The post's author deletes any comment under it; a commenter their own.
    func deleteComment(_ postId: String, _ comment: Comment) async throws {
        if moderatesLive(postId), let live = guest.live {
            try await live.deleteComment(post: postId, id: comment.id, own: isOwnComment(comment))
        }
        goneComments.insert(comment.id)
        if let index = state.posts.firstIndex(where: { $0.id == postId }) { state.posts[index].comments.removeAll { $0.id == comment.id } }
    }

    func isOwnComment(_ comment: Comment) -> Bool {
        CommentCopy.isOwn(comment, meId: state.me.id, meName: state.me.name)
    }

    /// Comments without blocked people's and the ones gone this launch.
    func shownComments(_ comments: [Comment]) -> [Comment] {
        comments.filter { !isBlocked($0.authorId) && !goneComments.contains($0.id) }
    }
}

/// A local notification for a hidden post while the app is in the background (the native stand-in
/// for the web push, root AGENTS.md allowed difference 3): ids only in the payload, the same words
/// as the banner; tapping it opens the link (`ModerationNotifications.delegate`).
@MainActor
enum ModerationNotifications {
    static let linkKey = "moderation-link"
    static let noticeKey = "moderation-notice"

    static func post(_ notice: ModerationNotice) {
        let content = UNMutableNotificationContent()
        content.title = ModerationCopy.bannerTitle(notice)
        content.body = ModerationCopy.bannerBody
        content.threadIdentifier = "moderation"
        content.userInfo = [linkKey: notice.link, noticeKey: notice.id]
        let request = UNNotificationRequest(identifier: "moderation-\(notice.id)", content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    /// Opens a tapped moderation notification's link (other notifications are left alone).
    final class Delegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
        weak var model: AppModel?

        func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                    withCompletionHandler completionHandler: @escaping () -> Void) {
            let info = response.notification.request.content.userInfo
            if let link = info[ModerationNotifications.linkKey] as? String {
                let notice = info[ModerationNotifications.noticeKey] as? String
                Task { @MainActor [weak self] in self?.model?.openModerationLink(link, notice: notice) }
            }
            completionHandler()
        }

        // No `willPresent`: as before, notifications are not shown while the app is open (the
        // in-app banner and the chat reminders' own UI cover that).
    }

    static let delegate = Delegate()

    /// Installed once at launch.
    static func install(_ model: AppModel) {
        delegate.model = model
        UNUserNotificationCenter.current().delegate = delegate
    }
}
