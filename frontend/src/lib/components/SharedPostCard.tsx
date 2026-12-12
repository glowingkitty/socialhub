import { useId, useLayoutEffect, useRef, useState } from "react";
import { postMedia } from "#lib/demo-post-store";
import { avatarSrc, pictureSrc } from "#lib/media";
import { postHasAi } from "#lib/post-ai";
import { locationText } from "#lib/post-location";
import { formatPostTime, postCreatedAt, usePostClock } from "#lib/post-time";
import { needsShowMore, useSharedPost, type SharedPostState } from "#lib/shared-items";
import type { Person, Post, SharedItem } from "#lib/types";
import AudienceIcon from "./AudienceIcon";
import { AiLabel } from "./MediaBadges";
import { t } from "#lib/i18n";
import "./SharedPostCard.css";

type SharedPost = Extract<SharedItem, { kind: "post" }>;

interface Props {
  item: SharedPost;
  /** Opens the post in the full-screen post view. */
  onOpen: (postId: string) => void;
  /** Tests and previews: a fixed state instead of looking the post up. */
  state?: SharedPostState;
}

/** What the card shows: the current post when it loaded, else the sender's snapshot. */
interface View {
  author: string;
  avatar: string;
  created?: number;
  location?: string;
  text: string;
  audience: SharedPost["audience"];
  thumbnail?: string;
  video: boolean;
  mediaCount: number;
  ai: boolean;
}

function fromPost(post: Post, author: Person): View {
  const media = postMedia(post);
  const first = media[0];
  const image = first ? first.thumbnail || first.feed : post.image;
  const portrait = first ? first.height > first.width : post.mediaLayout === "portrait";
  return {
    author: author.name, avatar: avatarSrc(author), created: postCreatedAt(post),
    location: post.location ? locationText(post.location) : undefined, text: post.text, audience: post.audience,
    thumbnail: image ? pictureSrc(`post/${post.id}`, image, portrait ? "portrait" : "landscape") : undefined,
    video: first ? first.kind === "video" : !!post.video,
    mediaCount: media.length || (post.image || post.video ? 1 : 0), ai: postHasAi(post),
  };
}

function fromSnapshot(item: SharedPost): View {
  const created = item.createdAt ? Date.parse(item.createdAt) : NaN;
  return {
    author: item.author ?? "", avatar: item.author ? avatarSrc({ id: item.authorId ?? `shared:${item.author}`, name: item.author, avatar: "" }) : "",
    created: Number.isFinite(created) ? created : undefined, location: item.location, text: item.text ?? "",
    audience: item.audience, video: item.mediaKind === "video", mediaCount: item.mediaCount ?? 0, ai: !!item.ai,
  };
}

/**
 * A post shared into a chat (docs/specs/chat-shared-items.md): author, time, place, text with
 * "Show more", the first photo or video with a "+N" badge, the audience icon and the AI label.
 * Built on this device from the post itself; a post this reader may not see shows a neutral card.
 */
export default function SharedPostCard({ item, onOpen, state: fixed }: Props) {
  const looked = useSharedPost(item);
  const state = fixed ?? looked;
  const now = usePostClock();
  const [expanded, setExpanded] = useState(false);
  const textId = useId();
  const textRef = useRef<HTMLParagraphElement>(null);
  // "Show more" only when the four-line clamp actually hides text (measured; estimated before layout).
  const [clamped, setClamped] = useState<boolean | undefined>(undefined);
  useLayoutEffect(() => {
    const element = textRef.current;
    if (!element || expanded) return;
    const measure = () => setClamped(element.scrollHeight > element.clientHeight + 1);
    measure();
    if (typeof ResizeObserver !== "function") return;
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    return () => observer.disconnect();
  });
  if (state.state === "deleted" || state.state === "unavailable") {
    const deleted = state.state === "deleted";
    return (
      <div className="shared-post-card unavailable" data-component="SharedPostCard" data-state={state.state}
        data-testid={deleted ? "shared-post-deleted" : "shared-post-unavailable"} role="note">
        <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          {deleted ? <path d="M4 7h16M9 7V4h6v3m-8 0 1 13h8l1-13M10 11v6m4-6v6" />
            : <><rect x="5" y="10" width="14" height="10" rx="2" /><path d="M8 10V7a4 4 0 0 1 8 0v3" /></>}
        </svg>
        <span>{t(deleted ? "sharing.postDeleted" : "sharing.postUnavailable")}</span>
      </div>
    );
  }
  const view = state.state === "available" ? fromPost(state.post, state.author) : fromSnapshot(item);
  const loading = state.state === "loading" && !view.author;
  const long = expanded || (clamped ?? needsShowMore(view.text));
  const extra = view.mediaCount - 1;
  const name = view.author || t("sharing.postLoading");
  const open = () => onOpen(item.id);
  return (
    // The header is the card's control for keyboards and screen readers; a tap anywhere on the
    // card (except "Show more") opens the post too.
    <div className="shared-post-card" data-component="SharedPostCard" data-state={state.state} data-testid="shared-post-card"
      data-audience={view.audience} onClick={(event) => { event.stopPropagation(); open(); }}>
      <button type="button" className="shared-post-open" aria-label={t("sharing.a11yOpenPost", { name })}
        aria-describedby={view.text ? textId : undefined} onClick={(event) => { event.stopPropagation(); open(); }}>
        {view.avatar ? <img className="shared-post-avatar" src={view.avatar} alt="" width={28} height={28} draggable={false} />
          : <span className="shared-post-avatar" aria-hidden="true" />}
        <span className="shared-post-who">
          <strong dir="auto">{loading ? t("sharing.postLoading") : view.author}</strong>
          {view.created !== undefined || view.location ? (
            <small dir="auto">
              {view.created !== undefined ? <time dateTime={new Date(view.created).toISOString()}>{formatPostTime(view.created, now, true)}</time> : null}
              {view.created !== undefined && view.location ? " · " : null}
              {view.location ?? null}
            </small>
          ) : null}
        </span>
        <span className="shared-post-audience" data-audience={view.audience}><AudienceIcon kind={view.audience} size={16} /></span>
      </button>
      {view.text ? (
        <p id={textId} ref={textRef} className="shared-post-text" dir="auto" data-expanded={expanded || undefined}>{view.text}</p>
      ) : null}
      {long ? (
        <button type="button" className="shared-post-more-text" data-testid="shared-post-show-more" aria-expanded={expanded}
          aria-controls={textId} onClick={(event) => { event.stopPropagation(); setExpanded(!expanded); }}>
          {t(expanded ? "sharing.showLess" : "sharing.showMore")}
        </button>
      ) : null}
      {view.mediaCount > 0 ? (
        <span className="shared-post-media" data-video={view.video || undefined}>
          {view.thumbnail ? <img src={view.thumbnail} alt="" loading="lazy" decoding="async" draggable={false} /> : null}
          {view.ai ? <AiLabel compact className="shared-post-ai" /> : null}
          {view.video ? (
            <span className="shared-post-play" role="img" aria-label={t("sharing.a11yVideo")}>
              <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true"><path d="M8 5.5v13l10.5-6.5z" fill="currentColor" /></svg>
            </span>
          ) : null}
          {extra > 0 ? <span className="shared-post-more" aria-label={t("sharing.a11yMoreMedia", { count: extra })}>{t("sharing.moreMedia", { count: extra })}</span> : null}
        </span>
      ) : view.ai ? <AiLabel className="shared-post-ai inline" /> : null}
    </div>
  );
}
