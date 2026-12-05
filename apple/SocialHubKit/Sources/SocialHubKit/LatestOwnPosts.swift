import Foundation

/// "Your latest post" above the Posts feed (owner decision, 5 Dec 2026; web PostsPage `ownMedia`,
/// LatestOwnPost.tsx): the list shows the latest own post as a compact row, the grid one row of the
/// latest own photo and video posts, as many as the grid has columns. Own posts never appear in the
/// others' grid. Native views: LatestOwnPost.swift.
public enum LatestOwnPosts {
    /// The most tiles the grid row can show (the widest grid has 3 columns; web `LATEST_OWN_GRID_MAX`).
    public static let gridMax = 3

    /// A post with a photo or video, also one whose media is still decrypting (web `hasPostMedia`).
    public static func hasMedia(_ post: Post) -> Bool {
        post.attachments?.isEmpty == false || post.image != nil || post.video != nil || post.pendingMediaCount > 0
    }

    /// The grid row: the newest own media posts among `visible` (already filtered by search,
    /// circles and visibility), text-only posts skipped, one per column.
    public static func gridRow(_ visible: [Post], userID: String, columns: Int) -> [Post] {
        Array(PostCircles.ownPostsNewestFirst(visible, userID: userID).filter(hasMedia).prefix(min(max(columns, 0), gridMax)))
    }

    /// The small line under the row's text: "today, 18:20 · xHain".
    public static func meta(_ post: Post, now: Date) -> String {
        [PostTime.label(post, now: now), post.location.map(PostLocations.text) ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /// The row's text; a post without text names its media.
    public static func rowText(_ post: Post) -> String {
        let text = post.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        let video = post.attachments?.first?.isVideo == true || post.video != nil
        return video ? "Video" : hasMedia(post) ? "Photo" : ""
    }
}
