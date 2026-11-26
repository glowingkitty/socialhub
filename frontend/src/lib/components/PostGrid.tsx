import MediaThumbnail from "./MediaThumbnail";
import DummyLabel from "./DummyLabel";
import type { Post } from "#lib/types";
import { postMedia } from "#lib/demo-post-store";
import { mediaDuration } from "#lib/demo-post-media";
import { ui } from "#lib/demo";
import { picturePlaceholder, pictureSrc } from "#lib/media";
import "./PostGrid.css";

interface Props {
  posts: Post[];
  latestId?: string;
  dummy?: boolean;
  onOpen: (post: Post) => void;
}

export function hasPostMedia(post: Post) {
  return !!(postMedia(post).length || post.image || post.video);
}

export default function PostGrid({ posts, latestId, dummy, onOpen }: Props) {
  return (
    <div className="collection-grid-container post-grid-container" data-component="PostGrid">
      <div className="collection-grid post-grid">
        {posts.filter((post) => post.id === latestId || hasPostMedia(post)).map((post) => {
          const attachments = postMedia(post);
          const first = attachments[0];
          const isVideo = first?.kind === "video" || !!post.video;
          const latest = latestId === post.id;
          const media = hasPostMedia(post);
          const key = `post/${post.id}`;
          return (
            <MediaThumbnail
              pinchEnabled={media}
              key={post.id}
              className="post-grid-tile"
              data-pinned-post={latest || undefined}
              data-post-id={post.id}
              data-author-id={post.authorId}
              data-post-highlight={post.id === ui.publishedPostId || undefined}
              aria-label={`Open ${isVideo ? "video" : media ? "photo" : "text"} post${post.text ? `: ${post.text}` : ""}${dummy ? ", dummy post" : ""}`}
              onOpen={() => onOpen(post)}
            >
              {media ? <img
                src={first?.thumbnail ?? (post.image ? pictureSrc(key, post.image, "square") : picturePlaceholder(key, "square"))}
                alt={post.imageAlt || ""}
                loading="lazy"
                decoding="async"
                width={400}
                height={400}
              /> : <span className="post-grid-text">{post.text}</span>}
              {dummy ? <DummyLabel overlay /> : null}
              {latest && <span className="post-grid-latest">Your latest post</span>}
              {isVideo ? (
                <span className="post-grid-play" data-duration={first?.duration !== undefined || undefined} aria-hidden={first?.duration === undefined}>
                  <svg width="16" height="16" viewBox="0 0 16 16"><path fill="currentColor" d="M5 2.5v11l8-5.5z" /></svg>
                  {first?.duration !== undefined && mediaDuration(first.duration)}
                </span>
              ) : null}
              {attachments.length > 1 && <span className="post-attachment-badge">{attachments.length} photos</span>}
            </MediaThumbnail>
          );
        })}
      </div>
    </div>
  );
}
