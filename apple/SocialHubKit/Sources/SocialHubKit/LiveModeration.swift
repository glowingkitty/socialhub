// Moderation on the live core (docs/specs/posting.md "Reports", "Editing", "Comments", "Paid
// partnership", "Strikes"): reports with an immediate answer, the reporter's human-review request,
// editing one's post, deleting comments, appeals and the paid partnership label. Every decision
// is the server's; the ops and their JSON are the web worker's (crates/socialhub-web-core
// `Session::call`: report {kind, id, category, hide}, report_human_review, post_edit,
// comment_delete, post_appeal, post_paid_partnership, preference_set).
//
// Web counterparts: frontend/src/lib/backend/real.ts (reportPost, requestHumanReview, hide, edit,
// deleteComment, appeal, setPaidPartnership), frontend/src/lib/blocks.ts (blocked_people)
import Foundation

public enum LiveModerationArgs {
    /// `report` with a category: the answer comes at once; `hide: false` keeps it in this feed.
    public static func report(id: String, category: ReportCategory, hide: Bool) -> JSONValue {
        ["kind": "post", "id": .string(id), "category": .string(category.rawValue), "hide": .bool(hide)]
    }

    /// `post_edit`: `{id, text?, location? (null removes)}`; media stay. `location` nil: unchanged.
    public static func edit(id: String, text: String?, location: PostLocation??) -> JSONValue {
        var args: JSONValue = ["id": .string(id)]
        if let text { args["text"] = .string(text) }
        if let location {
            args["location"] = location.map { place in
                ["precision": .string(place.precision), "label": .string(place.label),
                 "lat_e6": .number((place.latitude * 1e6).rounded()), "lon_e6": .number((place.longitude * 1e6).rounded())]
            } ?? .null
        }
        return args
    }
}

extension LiveSession {
    /// Reports a post or comment by category and returns the answer (picking the category is the
    /// confirmation). With `hide` it leaves this account's feed.
    public func reportPost(_ id: String, category: ReportCategory, hide: Bool = false) async throws -> ReportAnswer {
        let result = try await call("report", LiveModerationArgs.report(id: id, category: category, hide: hide))
        if hide { forgetPost(id) }
        return ReportAnswer(result) ?? ReportAnswer(id: result["id"].text ?? "", result: .unavailable)
    }

    public func postReportReceipt(_ id: String) async throws -> ReportAnswer? {
        ReportAnswer(try await call("post_report_receipt", ["id": .string(id)]))
    }

    /// Hides a post or comment on this account without filing another report.
    public func hideReported(_ id: String) async throws {
        _ = try await call("post_hide", ["id": .string(id)])
    }

    /// The reporter disagrees: a person looks at the report.
    public func requestHumanReview(_ reportId: String, note: String = "") async throws {
        _ = try await call("report_human_review", ["id": .string(reportId), "note": .string(note)])
    }

    public func postEditHistory(_ id: String) async throws -> [PostEditVersion] {
        let result = try await call("post_edit_history", ["id": .string(id)])
        return result["versions"].array?.compactMap(PostEditVersion.init) ?? []
    }

    /// Edits one's post (text and place). A public edit is checked first; blocked or held it is not
    /// applied and the previous version stays.
    public func editPost(_ id: String, text: String?, location: PostLocation??) async throws -> EditResult {
        let result = EditResult(try await call("post_edit", LiveModerationArgs.edit(id: id, text: text, location: location)))
        if result.applied { try? await refreshFeed() }
        return result
    }

    /// The post's author deletes any comment under it; a commenter deletes their own with `post_delete`.
    public func deleteComment(post: String, id: String, own: Bool) async throws {
        if own { _ = try await call("post_delete", ["id": .string(id)]) }
        else { _ = try await call("comment_delete", ["post": .string(post), "id": .string(id)]) }
    }

    /// Appeals a removal or strike of one's post or comment: a person reviews it.
    public func appealPost(_ id: String, note: String = "") async throws -> String {
        let result = try await call("post_appeal", ["id": .string(id), "note": .string(note)])
        let status = result["status"].text ?? "pending"
        if let index = posts?.firstIndex(where: { $0.id == id }) {
            posts?[index].appeal = PostAppeal(status: status)
            onChange?()
        }
        return status
    }

    /// "This is wrong": asks for a human review of the account's freeze, once per freeze.
    public func requestFreezeReview(note: String) async throws {
        _ = try await call("moderation_freeze_review", ["note": .string(note)])
    }

    /// Sets or clears the paid partnership label (also the answer a waiting post needs; it is then
    /// published or held). Returns the post's status.
    @discardableResult
    public func setPaidPartnership(_ id: String, paid: Bool) async throws -> String? {
        let result = try await call("post_paid_partnership", ["id": .string(id), "paid_partnership": .bool(paid)])
        try? await refreshFeed()
        return result["status"].text
    }

    /// A reported, hidden or blocked post leaves this device's feed until the next refresh agrees.
    public func forgetPost(_ id: String) {
        guard posts?.contains(where: { $0.id == id }) == true else { return }
        posts?.removeAll { $0.id == id }
        onChange?()
    }
}
