import { postGatherings } from "#lib/post-gatherings";
import MediaThumbnail from "./MediaThumbnail";
import DummyLabel from "./DummyLabel";
import MediaBadges from "./MediaBadges";
import type { Post } from "#lib/types";
import { pendingMediaCount, postMedia } from "#lib/demo-post-store";
import { mediaDuration } from "#lib/demo-post-media";
import { postHasAi } from "#lib/post-ai";
import { ui } from "#lib/demo";
import { picturePlaceholder, pictureSrc } from "#lib/media";
import type { Windowing } from "#lib/windowing";
import "./PostGrid.css";

interface Props {
  posts: Post[];
  latestId?: string;
  dummy?: boolean;
  /** Long feeds: only tiles near the viewport render their image and badges. */
  windowing?: Windowing;
  onOpen: (post: Post) => void;
}

export function hasPostMedia(post: Post) {
  return !!(postMedia(post).length || pendingMediaCount(post) || post.image || post.video);
}

/** The square thumb a grid tile shows. */
export function gridImageSrc(post: Post): string {
  const key = `post/${post.id}`;
  return postMedia(post)[0]?.thumbnail ?? (post.image ? pictureSrc(key, post.image, "square") : picturePlaceholder(key, "square"));
}

export default function PostGrid({ posts, latestId, dummy, windowing, onOpen }: Props) {
  return (
    <div className="collection-grid-container post-grid-container" data-component="PostGrid">
      <div className="collection-grid post-grid">
        {posts.filter((post) => post.id === latestId || hasPostMedia(post)).map((post) => {
          const visibleText = postGatherings(post.text).text;
          const attachments = postMedia(post);
          const first = attachments[0];
          const isVideo = first?.kind === "video" || !!post.video;
          const latest = latestId === post.id;
          const media = hasPostMedia(post);
          const pending = media && !first && pendingMediaCount(post) > 0 && !post.image;
          const ai = postHasAi(post);
          const shown = windowing ? windowing.shown(post.id) : true;
          return (
            <MediaThumbnail
              pinchEnabled={media}
              key={post.id}
              ref={windowing?.ref(post.id)}
              className="post-grid-tile"
              data-pinned-post={latest || undefined}
              data-post-id={post.id}
              data-author-id={post.authorId}
              data-windowed={shown ? undefined : "placeholder"}
              data-post-highlight={post.id === ui.publishedPostId || undefined}
              aria-label={`Open ${isVideo ? "video" : media ? "photo" : "text"} post${visibleText ? `: ${visibleText}` : ""}${ai ? ", AI generated" : ""}${dummy || post.dummy ? ", dummy post" : ""}`}
              onOpen={() => onOpen(post)}
            >
              {!shown ? null : <>
                {pending ? <span className="post-grid-pending" aria-hidden="true" /> : media ? <img
                  src={gridImageSrc(post)}
                  alt={post.imageAlt || ""}
                  loading="lazy"
                  decoding="async"
                  width={400}
                  height={400}
                /> : <span className="post-grid-text">{visibleText}</span>}
                {dummy || post.dummy ? <DummyLabel overlay /> : null}
                {latest && <span className={`post-grid-latest${ai || isVideo || attachments.length > 1 ? " beside-badges" : ""}`}>Your latest post</span>}
                <MediaBadges ai={ai} compact>
                  {isVideo ? (
                    <span className="post-grid-play" data-duration={first?.duration !== undefined || undefined} aria-hidden={first?.duration === undefined}>
                      <svg width="16" height="16" viewBox="0 0 16 16"><path fill="currentColor" d="M5 2.5v11l8-5.5z" /></svg>
                      {first?.duration !== undefined && mediaDuration(first.duration)}
                    </span>
                  ) : null}
                  {attachments.length > 1 ? <span className="post-attachment-badge">{attachments.length} photos</span> : null}
                </MediaBadges>
              </>}
            </MediaThumbnail>
          );
        })}
      </div>
    </div>
  );
}
