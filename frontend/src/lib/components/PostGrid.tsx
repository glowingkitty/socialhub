import type { Post } from "#lib/types";
import { picturePlaceholder, pictureSrc } from "#lib/media";
import "./PostGrid.css";

interface Props {
  posts: Post[];
  onOpen: (post: Post) => void;
}

export function hasPostMedia(post: Post) {
  return !!(post.image || post.video);
}

export default function PostGrid({ posts, onOpen }: Props) {
  return (
    <div className="collection-grid-container post-grid-container" data-component="PostGrid">
      <div className="collection-grid post-grid">
        {posts.filter(hasPostMedia).map((post) => {
          const key = `post/${post.id}`;
          return (
            <button
              type="button"
              key={post.id}
              className="post-grid-tile"
              data-post-id={post.id}
              data-author-id={post.authorId}
              aria-label={`Open ${post.video ? "video" : "photo"} post: ${post.text}`}
              onClick={() => onOpen(post)}
            >
              <img
                src={post.image ? pictureSrc(key, post.image, "square") : picturePlaceholder(key, "square")}
                alt={post.imageAlt || ""}
                loading="lazy"
                decoding="async"
                width={400}
                height={400}
              />
              {post.video ? (
                <span className="post-grid-play" aria-hidden="true">
                  <svg width="16" height="16" viewBox="0 0 16 16"><path fill="currentColor" d="M5 2.5v11l8-5.5z" /></svg>
                </span>
              ) : null}
            </button>
          );
        })}
      </div>
    </div>
  );
}
