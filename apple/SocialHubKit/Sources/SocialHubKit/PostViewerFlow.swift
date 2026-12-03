import Foundation

// The full-screen post viewer's sequence, its layout numbers, the caption's expand button, and
// where closing leaves the list (owner requests, 29 Nov 2026).
//
// Web counterparts: frontend/src/lib/components/PostMediaViewer.tsx (`truncated`, the caption
// toggle, `onEnd`), PostMediaViewer.css (`--viewer-actions-half`, the 28px arrow gap),
// frontend/src/lib/components/viewer-gestures.ts (`end`), PostsOverview.tsx (`closeMedia`).

/// One step up or down in the viewer.
public enum PostViewerStep: Equatable, Sendable {
    /// Another photo or video of the same post.
    case attachment(Int)
    /// The neighbouring post, at this attachment.
    case post(index: Int, attachment: Int)
    /// Past the last post: the viewer closes (eased) and the list shows what follows.
    case end
    /// Nothing that way.
    case none
}

public enum PostViewerFlow {
    /// Release threshold for a rightward drag or a vertical drag past the end of the sequence.
    public static func shouldDismiss(distance: CGFloat, extent: CGFloat, velocity: CGFloat) -> Bool {
        guard distance > 0, velocity >= -0.2 else { return false }
        return distance >= extent * 0.2 || (velocity >= 0.5 && distance >= 24)
    }

    /// The step from post `post`, attachment `attachment`, by `direction` (-1 up, +1 down).
    /// `count(i)` is the number of attachments of post `i` (0 for a post with one fixture image).
    public static func step(_ direction: Int, post: Int, attachment: Int, posts: Int,
                            count: (Int) -> Int, closesPastEnd: Bool) -> PostViewerStep {
        guard direction != 0, posts > 0 else { return .none }
        let next = attachment + direction
        if next >= 0, next < count(post) { return .attachment(next) }
        let adjacent = post + direction
        if adjacent >= 0, adjacent < posts {
            return .post(index: adjacent, attachment: direction < 0 ? max(0, count(adjacent) - 1) : 0)
        }
        return direction > 0 && closesPastEnd ? .end : .none
    }

    /// Where the list goes once the viewer closed.
    /// - `shownIDs`: the posts shown in the list, in order (the feed's paged posts).
    /// - `pinnedID`: the latest own post shown above the list (it counts as before the first post).
    /// - `paged`: the list has "Around you" breaks and "Show more posts" (the main feed).
    public static func landing(_ exit: PostViewerExit, shownIDs: [String], pinnedID: String? = nil,
                               hasMore: Bool, paged: Bool) -> PostViewerLanding {
        guard exit.ended else { return exit.last == exit.opened ? .stay : .post(exit.last) }
        guard paged else { return .post(exit.last) }
        let position = shownIDs.firstIndex(of: exit.last) ?? (exit.last == pinnedID ? -1 : nil)
        guard let position else { return .post(exit.last) }
        if let end = PostPaging.breakEnd(after: position, shown: shownIDs.count, hasMore: hasMore) {
            return .pageBreak(end: end)
        }
        return hasMore ? .showMore : .post(exit.last)
    }
}

/// How the viewer was left: the post it was opened on, the post last viewed, and whether it
/// closed by going past the last post.
public struct PostViewerExit: Equatable, Sendable {
    public var opened: String
    public var last: String
    public var ended: Bool

    public init(opened: String, last: String, ended: Bool) {
        self.opened = opened
        self.last = last
        self.ended = ended
    }
}

/// Where the list scrolls after the viewer closed (web PostsOverview `closeMedia`).
public enum PostViewerLanding: Equatable, Sendable {
    /// The post it was opened on is still the one in view.
    case stay
    /// Bring the post last viewed into view (centred).
    case post(String)
    /// The "Around you" break after this many posts (its top in view).
    case pageBreak(end: Int)
    /// The "Show more posts" button after the last post.
    case showMore
}

/// The viewer's right-hand column: like and comment stacked and centred, the up and down arrows
/// a clear gap above and below them (web `.media-actions`, `.viewer-previous/.viewer-next`).
public enum PostViewerLayout {
    public static let actionHeight: Double = 44
    public static let actionWidth: Double = 56
    public static let actionGap: Double = 8
    /// Gap between the like/comment stack and each arrow.
    public static let arrowGap: Double = 28
    public static let arrowSize: Double = 44

    /// Half the like/comment stack (web `--viewer-actions-half`: 48px; none in draft mode).
    public static func actionsHalf(draft: Bool) -> Double {
        draft ? 0 : (2 * actionHeight + actionGap) / 2
    }

    /// Distance from the screen's middle to each arrow's centre.
    public static func arrowCentreOffset(draft: Bool) -> Double {
        actionsHalf(draft: draft) + arrowGap + arrowSize / 2
    }
}

/// The caption's "show full text" button (web `.viewer-caption-toggle`).
public enum PostViewerCaption {
    /// The two-line preview is really cut: its full height is taller than what is shown.
    public static func isCut(full: Double, shown: Double) -> Bool { full > shown + 1 }

    /// Only for a cut caption (or to collapse an open one), and never while the comments are
    /// open or still closing, so it can't cover them.
    public static func showsToggle(truncated: Bool, captionOpen: Bool, commentsOpen: Bool, commentsClosing: Bool) -> Bool {
        (truncated || captionOpen) && !commentsOpen && !commentsClosing
    }
}

extension PostPaging {
    /// The break that follows the post at `position` (its `end`), or nil when none follows
    /// (web PostsOverview `closeMedia`: the first "Around you" after the post last viewed).
    /// Position -1 is the pinned latest own post above the list.
    public static func breakEnd(after position: Int, shown: Int, hasMore: Bool, pageSize: Int = pageSize) -> Int? {
        let size = max(1, pageSize)
        let end = (max(0, position) / size + 1) * size
        return breakAfter(end: end, shown: shown, hasMore: hasMore, pageSize: size) ? end : nil
    }
}
