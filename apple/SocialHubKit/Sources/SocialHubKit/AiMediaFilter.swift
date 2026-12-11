// "Hide AI-generated media" (owner request, 29 Nov 2026): a Posts filter that hides posts whose
// media carry the AI label, in the Posts feed and in every profile's Posts tab, in list, grid and
// map views. It works only from the labels already on posts (public media checked by the server);
// encrypted posts are never checked, so nothing is guessed and they are never hidden. The choice is
// remembered on the device and, for accounts, in the private settings record (`preferences`,
// end-to-end encrypted in the shared Rust core, synced to the account's other devices).
//
// Web counterparts: frontend/src/lib/ai-filter-rules.ts, frontend/src/lib/ai-filter.ts,
// frontend/src/lib/components/AiMediaToggle.tsx, PostsOverview.tsx (`aiHidden`, `pinnedCollapsed`).
import Foundation

public enum AiMediaFilter {
    /// This device's choice (web localStorage key of the same name).
    public static let storageKey = "socialhub-hide-ai-media"
    /// The account's synced private setting (core `preferences` / `preference_set`).
    public static let preferenceKey = "hide_ai_media"

    public static var toggleLabel: String { L10n.Posts.hideAiMedia }
    public static var collapsedText: String { L10n.Posts.pinnedAiHidden }
    public static var showPost: String { L10n.Posts.showPost }
    public static var showThem: String { L10n.Posts.showThem }

    /// Posts with AI-labelled media (only labels the server attached; web `hasAiMedia`).
    public static func hasAiMedia(_ post: Post) -> Bool { PostAI.hasAi(post) }

    /// The posts to show and how many the filter took out (web `withoutAiMedia`).
    public static func split(_ posts: [Post], hide: Bool) -> (kept: [Post], hidden: Int) {
        guard hide else { return (posts, 0) }
        let kept = posts.filter { !hasAiMedia($0) }
        return (kept, posts.count - kept.count)
    }

    /// "1 post with AI media hidden" / "3 posts with AI media hidden" (web `hiddenAiText`).
    public static func hiddenText(_ count: Int) -> String {
        L10n.Posts.aiHiddenCount(count: count)
    }

    /// The pinned latest own post is shown collapsed (not hidden) while the filter is on.
    public static func collapsesPinned(_ pinned: Post?, hide: Bool) -> Bool {
        guard hide, let pinned else { return false }
        return hasAiMedia(pinned)
    }

    /// The account's synced value from the core's `preferences` answer; nil when it has none.
    public static func synced(_ preferences: JSONValue?) -> Bool? {
        preferences?[preferenceKey].bool
    }
}

extension LiveSession {
    /// The account's private settings (`{key: value}`, end-to-end encrypted owner record); nil for
    /// guests, who keep such settings on the device only (web real.ts `preferences.get`).
    public func loadPreferences() async throws -> JSONValue? {
        guard phase == .signedIn else { return nil }
        return try await call("preferences")
    }

    /// One private setting on every device of the account (web real.ts `preferences.set`).
    public func setPreference(_ key: String, _ value: JSONValue) async throws {
        guard phase == .signedIn else { return }
        try await call("preference_set", ["key": .string(key), "value": value])
    }
}
