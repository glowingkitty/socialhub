import { postGatherings } from "#lib/post-gatherings";
/**
 * "Your latest post" above the feed (owner decision, 5 Dec 2026). The heading has the same large
 * style as the city heading below it.
 * - List view: one compact row, only slightly taller than a post's profile circle: the avatar,
 *   the text cut to two lines with the time and place in small text, and a square thumbnail when
 *   the post has media. Tapping it opens that post right here (PostsOverview decides how); the
 *   picture is a separate button that opens your profile on its Posts tab.
 * - Grid view: one row of the latest own photo or video posts, as many as the grid has columns
 *   (CSS hides the rest), text-only posts skipped. Own posts never appear in the others' grid.
 * Native: LatestOwnPost.swift.
 */
import { useId, type ReactNode } from "react";
import type { Post } from "#lib/types";
import { personById, ui } from "#lib/demo";
import { avatarSrc } from "#lib/media";
import { formatPostTime, postCreatedAt, usePostClock } from "#lib/post-time";
import { locationText } from "#lib/post-location";
import PostGrid, { gridImageSrc, hasPostMedia } from "./PostGrid";
import PostAudioPlayer from "./PostAudioPlayer";
import { mediaUnavailable, pendingMediaCount, postAudio, postMedia } from "#lib/demo-post-store";
import { REFINED } from "#lib/refined";
import SectionHeader from "./SectionHeader";
import "./SectionList.css";
import "./LatestOwnPost.css";
import { t } from "#lib/i18n";

/** The most own media posts the grid row can show (the widest grid has 3 columns). */
export const LATEST_OWN_GRID_MAX = 3;

function Heading({ id, kicker }: { id: string; kicker?: string }) {
  return (
    <header className="group-heading latest-own-heading" data-component="SectionList">
      {REFINED ? <SectionHeader id={id} level={2} icon="pencil" kicker={kicker}>{t("posts.yourLatestPost")}</SectionHeader>
        : <h2 id={id} className="group-title" data-component="SectionList">{t("posts.yourLatestPost")}</h2>}
    </header>
  );
}

/** `collapsed`: shown in place of the row (the AI filter hides the post's media). */
export function LatestOwnRow({ post, onOpen, onAuthor, collapsed, covered }: { post: Post; onOpen: () => void; onAuthor: (id: string) => void; collapsed?: ReactNode; covered?: boolean }) {
  const id = useId();
  const now = usePostClock();
  const created = postCreatedAt(post);
  const author = personById(post.authorId);
  const media = hasPostMedia(post);
  // Could not be loaded (Marco, 12 Dec 2026): a clear mark, not an empty thumb (Apple LatestOwnPost).
  const unavailable = pendingMediaCount(post) > 0 && mediaUnavailable(post);
  const first = postMedia(post)[0];
  const clip = postAudio(post.id);
  const video = first?.kind === "video" || !!post.video;
  const time = created === undefined ? post.time : formatPostTime(created, now);
  const meta = [time, post.location ? locationText(post.location) : ""].filter(Boolean).join(" · ");
  const visibleText = postGatherings(post.text).text.trim() || post.poll?.questions[0]?.prompt || "";
  const text = visibleText || (video ? t("posts.latestVideo") : media ? t("posts.latestPhoto") : clip ? t("composer.postAudio") : "");
  return (
    <section className="latest-own-post" aria-labelledby={id} data-latest-own="list" data-component="LatestOwnPost">
      <Heading id={id} kicker={time} />
      {collapsed ?? <div className="latest-own-row" data-pinned-post data-post-id={post.id} data-author-id={post.authorId}
        data-has-media={media || undefined}
        data-has-audio={clip ? true : undefined}
        data-post-highlight={post.id === ui.publishedPostId || undefined}
        data-component="LatestOwnPost">
        {clip && <PostAudioPlayer key={post.id} clip={clip} allowAutoplay covered={covered} />}
        {/* The picture is its own tap target: your profile on its Posts tab (owner, 6 Dec 2026). */}
        {REFINED ? null : <button type="button" className="latest-own-author" aria-label={t("posts.a11yOpenYourProfile")}
          onClick={() => onAuthor(post.authorId)} data-component="LatestOwnPost">
          <img className="latest-own-avatar" src={avatarSrc(author)} alt="" width={47} height={47} data-component="LatestOwnPost" />
        </button>}
        <button type="button" className="latest-own-open"
          aria-label={visibleText ? t("posts.a11yOpenLatestText", { text: visibleText }) : t("posts.a11yOpenLatest")}
          onClick={onOpen} data-component="LatestOwnPost">
          <span className="latest-own-body" data-component="LatestOwnPost">
            <span className="latest-own-text" data-component="LatestOwnPost">{text}</span>
            {meta && !REFINED ? <small className="latest-own-meta" data-component="LatestOwnPost">{meta}</small> : null}
          </span>
          {media ? (
            <span className="latest-own-thumb" data-latest-thumb data-component="LatestOwnPost">
              {unavailable ? (
                <svg className="latest-own-unavailable" role="img" aria-label={t("posts.mediaUnavailable")} width="14" height="14" viewBox="0 0 16 16">
                  <path fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinejoin="round" d="M8 1.8 15 14H1z" />
                  <path stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" d="M8 6.2v3.6M8 11.9v.1" />
                </svg>
              ) : <img src={gridImageSrc(post)} alt="" width={47} height={47} loading="lazy" decoding="async" />}
              {video ? <svg className="latest-own-play" width="14" height="14" viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M5 2.5v11l8-5.5z" /></svg> : null}
            </span>
          ) : null}
        </button>

      </div>}
    </section>
  );
}

export function LatestOwnGrid({ posts, dummy, onOpen }: { posts: Post[]; dummy?: boolean; onOpen: (post: Post) => void }) {
  const id = useId();
  const shown = posts.filter(hasPostMedia).slice(0, LATEST_OWN_GRID_MAX);
  if (!shown.length) return null;
  return (
    <section className="latest-own-post grid" aria-labelledby={id} data-latest-own="grid" data-component="LatestOwnPost">
      <Heading id={id} />
      <PostGrid posts={shown} dummy={dummy} onOpen={onOpen} />
    </section>
  );
}
