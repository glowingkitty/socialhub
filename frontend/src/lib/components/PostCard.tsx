import { refusedInLockdown } from "#lib/lockdown";
import PostPoll from "./PostPoll";
import PostAudioPlayer from "./PostAudioPlayer";
import { postAudio } from "#lib/demo-post-store";
import { gatheringLink, postGatherings, projectMentionsInPost, resolveGathering } from "#lib/post-gatherings";
import { openPanel } from "#lib/panels";
import MentionCard from "./MentionCard";
import { postReference } from "#lib/post-share-route";
import PostReport from "./PostReport";
import FeedVideo from "./FeedVideo";
import MediaThumbnail from "./MediaThumbnail";
import AudienceIcon from "./AudienceIcon";
import DummyLabel from "./DummyLabel";
import { Highlight } from "#lib/search";
import { mediaUnavailable, pendingMediaCount, postMedia, retryRemoteMedia } from "#lib/demo-post-store";
import { aiDisclosure, mediaIsAi, postHasAi } from "#lib/post-ai";
import MediaBadges from "./MediaBadges";
import { mediaDuration } from "#lib/demo-post-media";
import { formatPostTime, postCreatedAt, usePostClock } from "#lib/post-time";
import { backend } from "#lib/backend";
import { useGuestAccount } from "#lib/backend/guest";
import { notify } from "#lib/demo";
import { useContext, useLayoutEffect, useRef, useState, useId } from "react";
import { useStore } from "#lib/store";
import { useLocalValue } from "./component-state";
import "./PostCard.css";
import { REFINED } from "#lib/refined";
import Lucide from "./Lucide";
import type { Person, Post } from "#lib/types";
import { personById, saveDemo } from "#lib/demo";
import Icon from "./Icon";
import PostComments from "./PostComments";
import PostShare, { forgetSessionLink } from "./PostShare";
import PostMediaViewer from "./PostMediaViewer";
import { animateLike } from "./like-motion";
import ActionsMenu from "./ActionsMenu";
import PostEditDialog from "./PostEditDialog";
import PostEditHistory from "./PostEditHistory";
import StatementOfReasons, { categoryLabel } from "./StatementOfReasons";
import PostDetails, { hasExternalPosts } from "./PostDetails";
import PostAudienceDialog, { audienceChangeResult } from "./PostAudienceDialog";
import { postAuthorName } from "#lib/display-name";
import { downloadLabel, downloadPostMedia } from "#lib/post-download";
import Modal from "#lib/Modal";
import { demo } from "#lib/demo";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { locationText } from "#lib/post-location";
import { PostListScopeContext, PostsAsPublicContext, showPostOnMap } from "#lib/post-place";
import { easeInOut, reducedMotion } from "#lib/motion";
import { avatarSrc, picturePlaceholder, pictureSrc, videoOff } from "#lib/media";
import { t } from "#lib/i18n";
import { formatList } from "#lib/i18n/format";
import { dayFirstDate, type PlainKey } from "#lib/moderation-copy";
const sharedEditHistory = async (post: Post) => post.previousVersions ?? [];

interface Props {
  post: Post & {
    video?: string;
    mediaLayout?: "landscape" | "portrait";
  };
  query?: string;
  author?: Person;
  dummy?: boolean;
  guestPublic?: boolean;
  /** Opened by share link: shown plainly, without audience, likes, comments or actions. */
  sharedLink?: boolean;
  onAuthor: (id: string) => void;
  onMediaOpen?: (index: number) => void;
  startsWithComments?: boolean;
}
/** From this length the card may grow taller than the screen instead of squeezing its media (PostCard.css). */
const LONG_TEXT = 500;
export default function PostCard(props: Props) {
  useStore();
  const { post, query, onAuthor, onMediaOpen, startsWithComments = false } = props;
  const fullscreenRef = useLocalValue<number | null>(null);
  const created = postCreatedAt(post);
  const now = usePostClock();
  const guest = !!useGuestAccount();
  const author = props.author ?? personById(post.authorId);
  const gatherings = postGatherings(post.text);
  const reference = postReference(gatherings.text, location.origin);
  const links = [...gatherings.links, ...projectMentionsInPost(gatherings.text)
    .filter((mention) => !gatherings.links.some((target) => target.kind === "project" && target.id === mention.id))];
  const attachments = postMedia(post);
  const first = attachments[0];
  const clip = postAudio(post.id);
  const [audioPlaying, setAudioPlaying] = useState(false);
  const isVideo = first?.kind === "video" || !!post.video;
  // Cards show the feed size; the thumb underneath is the blur-up while it loads.
  const image = first ? first.feed || first.thumbnail : post.image;
  const portrait = first ? first.height > first.width : post.mediaLayout === "portrait";
  const shape = portrait ? "portrait" : "landscape";
  // A real post whose thumbs are still decrypting keeps a media box, so nothing jumps later.
  const pending = !first && !post.image && !post.video && pendingMediaCount(post) > 0;
  // Never a silent placeholder: media that could not be loaded says so and offers Try again.
  const unavailable = pending && mediaUnavailable(post);
  const ai = postHasAi(post);
  const videoPlaceholderVisible = !!post.video && videoOff(post.video);
  const heart = useRef<SVGSVGElement & HTMLSpanElement>(null);
  const burst = useRef<HTMLSpanElement>(null);
  const count = useRef<HTMLSpanElement>(null);
  const [liking, setLiking] = useState(false);
  const [menu, setMenu] = useState<{ x: number; y: number; opener: HTMLElement } | null>(null);
  const [dialog, setDialog] = useState<"" | "report" | "delete" | "guidelines" | "details" | "audience" | "stop" | "edit" | "history">("");
  const [answering, setAnswering] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const shared = !!props.sharedLink;
  // The list this card is in (feed or a profile's Posts tab): its place opens that list's map.
  const listScope = useContext(PostListScopeContext);
  // Your own profile seen as everyone sees it (`?view=public`).
  const asPublic = useContext(PostsAsPublicContext);
  const Author = props.guestPublic ? "div" : "button";
  const authorMetaId = useId();
  function openLocation() {
    showPostOnMap(post, listScope);
  }
  const openMedia = (index: number) => {
    if (shared) return;
    if (onMediaOpen) onMediaOpen(index);
    else fullscreenRef.current = index;
  };
  const own = !shared && post.authorId === demo.me.id;
  const external = hasExternalPosts(post, own);
  const posts = backend().posts;
  // Demo filler (demo-filler.ts): likes stay on this device, nothing else is sent.
  const dummy = !!props.dummy || !!post.dummy;
  const canManage = !shared && !props.guestPublic && !dummy && !!(own ? posts.remove : posts.report);
  const getEditHistory = shared ? (post.previousVersions?.length ? sharedEditHistory : undefined) : posts.editHistory;
  const canReadHistory = !dummy && !!post.editedAt && !!getEditHistory &&
    (!post.status || post.status === "published");
  const shareable = !dummy && (!post.status || post.status === "published");
  async function setProfilePin() {
    try {
      const at = await posts.setProfilePin!(post.id, !post.profilePinnedAt);
      post.profilePinnedAt = at ?? undefined;
      saveDemo();
      notify(at ? t("posts.pinnedProfile") : t("posts.unpinnedProfile"));
    } catch {
      notify(t("posts.pinRetry"));
    }
  }
  async function togglePaid() {
    const next = !post.paidPartnership;
    try {
      await posts.setPaidPartnership!(post.id, next);
      post.paidPartnership = next;
      saveDemo();
      notify(t(next ? "posts.paidMarked" : "posts.paidRemoved"));
    } catch {
      notify(t("posts.paidChangeError"));
    }
  }
  /** The answer a post waiting on "Is this a paid partnership?" needs; then it is published. */
  async function answerPaid(paid: boolean) {
    setAnswering(true);
    try {
      const result = await posts.setPaidPartnership!(post.id, paid);
      post.paidPartnership = paid;
      post.status = (result.status && result.status !== "published" ? result.status : undefined) as Post["status"];
      if (!post.status) delete post.status;
      saveDemo();
      notify(t(result.status === "held" ? "posts.paidHeldThanks" : "composer.shared"));
    } catch {
      notify(t("composer.answerError"));
    } finally {
      setAnswering(false);
    }
  }
  function like() {
    // Taking a like back always works.
    if (!post.liked && post.audience === "public" && refusedInLockdown("like", like)) return;
    const remote = dummy ? undefined : backend().posts.like;
    if (remote) {
      if (liking) return;
      setLiking(true);
      void remote(post).then(() => {
        animateLike({ heart: heart.current, burst: burst.current, count: count.current }, post.liked);
      }).catch((error: Error) => notify(error.message)).finally(() => setLiking(false));
      return;
    }
    post.liked = !post.liked;
    post.likes += post.liked ? 1 : -1;
    saveDemo();
    // Shared with the full-screen viewer (like-motion.ts); reduced motion: only the colour changes.
    animateLike({ heart: heart.current, burst: burst.current, count: count.current }, post.liked);
  }

  const [panel, setPanel] = useState<"comments" | null>(startsWithComments ? "comments" : null);
  const [mountedPanel, setMountedPanel] = useState(panel);
  // Sharing is a bottom sheet (ShareSheet), not a drawer of the card.
  const [sharing, setSharing] = useState(false);
  const centerOnOpen = useRef(false);
  const revealRef = useRef<HTMLDivElement>(null);
  const panelId = useId();
  const open = panel !== null;
  const names = [...new Set(post.comments.map(({ author }) => author))];
  const visibleNames = names.slice(0, 2);
  if (names.length > 2) visibleNames.push(t("posts.moreNames", { count: names.length - 2 }));
  const commentLabel = post.comments.length
    ? t("posts.commentSummary", { count: post.comments.length, names: formatList(visibleNames) })
    : t("posts.comment");

  function toggle(next: "comments" | "share") {
    if (next === "share") { setSharing(true); return; }
    centerOnOpen.current = panel !== next;
    if (panel === next) {
      setPanel(null);
    } else {
      setMountedPanel(next);
      setPanel(next);
    }
  }

  useLayoutEffect(() => {
    const element = revealRef.current;
    if (!element || (!centerOnOpen.current && open)) return;
    const finish = () => {
      if (open) centerPostPanel(element);
      else setMountedPanel(null);
    };
    if (reducedMotion()) {
      // Commit the open layout before measuring its scroll range.
      const frame = requestAnimationFrame(finish);
      return () => cancelAnimationFrame(frame);
    }
    const height = element.firstElementChild?.scrollHeight ?? 0;
    const current = element.getBoundingClientRect().height;
    const animation = element.animate({ height: [open ? "0px" : `${current || height}px`, open ? `${height}px` : "0px"] }, {
      duration: 300, easing: easeInOut,
    });
    animation.onfinish = finish;
    return () => animation.cancel();
  }, [panel, open]);

  return (
    <>
      <article
        data-node-id={portrait ? "118:920" : "154:2350"}
        className={[
          "post-card",
          portrait ? "portrait" : "",
          !image && !isVideo && !pending ? "text-only" : "",
        ]
          .filter(Boolean)
          .join(" ")}
        data-long-text={post.text.length > LONG_TEXT || post.text.split("\n").length > 8 || undefined}
        data-component="PostCard"
      >
        <header data-component="PostCard">
          {REFINED ? (
            // Picture and name open the author's profile; the line below has its own buttons:
            // who can see it (Post details), the share link and the place.
            <div className="post-head" data-component="PostCard">
              <Author onClick={props.guestPublic ? undefined : () => onAuthor(author.id)} className="author"
                aria-label={props.guestPublic ? undefined : own ? t("posts.a11yOpenYourProfile") : t("posts.a11yOpenProfile", { name: postAuthorName(author, post, shared, own) })}
                aria-describedby={props.guestPublic ? undefined : authorMetaId} data-component="PostCard">
                <img src={avatarSrc(author)} alt="" width={48} height={48} className="avatar" data-component="PostCard" />
                <strong data-component="PostCard"><Highlight text={postAuthorName(author, post, shared, own)} query={query} /></strong>
              </Author>
              <div className="post-meta" data-component="PostCard">
                {shared ? null : <button type="button" className="post-audience-icon" data-audience={post.audience} data-post-action="audience"
                  aria-label={t("posts.details")} title={t(AUDIENCE_LABEL[post.audience])} data-component="PostCard" onClick={() => setDialog("details")}>
                  <AudienceIcon kind={post.audience} size={14} external={external} />
                </button>}
                {own && !asPublic && post.sharedByLink && post.audience !== "public" ? <button type="button" className="post-link-icon" data-shared-by-link data-post-action="link"
                  aria-label={t("posts.a11ySharedByLink")} title={t("posts.sharedByLinkHint")} data-component="PostCard" onClick={() => { if (!sharing) toggle("share"); }}>
                  <Lucide name="link" size={14} />
                </button> : null}
                <span id={authorMetaId} className="post-meta-time" data-component="PostCard">
                  {created === undefined ? post.time : <time dateTime={new Date(created).toISOString()}>{formatPostTime(created, now)}</time>}
                  {post.editedAt ? <span className="post-edited" data-edited title={t("posts.editedAt", { date: dayFirstDate(post.editedAt, { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }) })}
                    data-component="PostCard"> {t("posts.editedMark")}</span> : null}
                </span>
                {post.location ? <>
                  <span aria-hidden="true">·</span>
                  {shared ? <span className="post-place" title={t("posts.sharedFrom", { place: locationText(post.location) })} data-component="PostCard">{locationText(post.location)}</span>
                    : <button type="button" className="post-place" data-post-action="location" aria-label={t("posts.showOnMap", { place: locationText(post.location) })}
                      onClick={openLocation} data-component="PostCard"><Highlight text={locationText(post.location)} query={query} /></button>}
                </> : null}
              </div>
            </div>
          ) : <div className="post-head-row" data-component="PostCard">
          {/* The picture and name are one tap target of their own: the author's profile on its
              Posts tab, never the post (owner request, 6 Dec 2026). */}
          <Author
            onClick={props.guestPublic ? undefined : () => onAuthor(author.id)}
            className={["author"].filter(Boolean).join(" ")}
            aria-label={props.guestPublic ? undefined : own ? t("posts.a11yOpenYourProfile") : t("posts.a11yOpenProfile", { name: postAuthorName(author, post, shared, own) })}
            aria-describedby={props.guestPublic ? undefined : authorMetaId}
            data-component="PostCard"
          >
            <img
              src={avatarSrc(author)}
              alt={""}
              width={47}
              height={47}
              className={["avatar"].filter(Boolean).join(" ")}
              data-component="PostCard"
            />
            <span data-component="PostCard">
              <strong data-component="PostCard"><Highlight text={postAuthorName(author, post, shared, own)} query={query} /></strong>
              <small id={authorMetaId} data-component="PostCard">
                {created === undefined ? post.time : <time dateTime={new Date(created).toISOString()}>{formatPostTime(created, now)}</time>}{" "}
                {post.editedAt ? <span className="post-edited" data-edited title={t("posts.editedAt", { date: dayFirstDate(post.editedAt, { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }) })}
                  data-component="PostCard">{t("posts.editedMark")} </span> : null}
                {post.location ? (
                  <span className="post-location" title={shared ? t("posts.sharedFrom", { place: locationText(post.location) }) : t("posts.showOnMap", { place: locationText(post.location) })}
                    data-post-action={shared ? undefined : "location"} data-component="PostCard"
                    onClick={shared ? undefined : (event) => { event.stopPropagation(); event.preventDefault(); openLocation(); }}>
                    <svg width="10" height="12" viewBox="0 0 10 12" aria-hidden="true">
                      <path d="M5 0a5 5 0 0 0-5 5c0 3.6 5 7 5 7s5-3.4 5-7a5 5 0 0 0-5-5Zm0 7a2 2 0 1 1 0-4 2 2 0 0 1 0 4Z" fill="currentColor" />
                    </svg>
                    <Highlight text={locationText(post.location)} query={query} />
                  </span>
                ) : null}
              </small>
            </span>
          </Author>
          {own && !asPublic ? (
            // Only the author sees who a post is for (owner request, 29 Nov 2026): icons, each its
            // own tap target, never part of the name's tap area.
            <span className="post-own-icons" data-component="PostCard">
              <button type="button" className="post-audience-icon" data-audience={post.audience} data-post-action="audience"
                aria-label={t("posts.details")} title={t(AUDIENCE_LABEL[post.audience])} data-component="PostCard"
                onClick={() => setDialog("details")}>
                <AudienceIcon kind={post.audience} external={external} />
              </button>
              {post.sharedByLink && post.audience !== "public" ? (
                <button type="button" className="post-link-icon" data-shared-by-link data-post-action="link"
                  aria-label={t("posts.a11ySharedByLink")} title={t("posts.sharedByLinkHint")} data-component="PostCard"
                  onClick={() => { if (!sharing) toggle("share"); }}>
                  <LinkIcon />
                </button>
              ) : null}
            </span>
          ) : !shared ? <button type="button" className="post-audience-icon" data-audience={post.audience} data-post-action="audience"
                aria-label={t("posts.details")} title={t(AUDIENCE_LABEL[post.audience])} data-component="PostCard"
                onClick={() => setDialog("details")}>
                <AudienceIcon kind={post.audience} external={external} />
              </button> : null}
          </div>}
          {post.paidPartnership ? <p className="post-paid-label" data-paid-partnership data-component="PostCard">{t("posts.paidLabel")}</p> : null}
          {post.location && !shared && !REFINED ? (
            // The place inside the author button opens the map by pointer; this is the same for keyboards and screen readers.
            <button type="button" className="post-location-button" data-component="PostCard" onClick={openLocation}>
              {t("posts.showOnMap", { place: locationText(post.location) })}
            </button>
          ) : null}
          {dummy ? <DummyLabel /> : null}
          {canManage || canReadHistory ? (
            <button type="button" className="post-options" aria-label={t("posts.a11yPostOptions")} aria-haspopup="menu" aria-expanded={!!menu}
              data-post-action="options" data-component="PostCard"
              onClick={(event) => {
                const box = event.currentTarget.getBoundingClientRect();
                setMenu(menu ? null : { x: box.right, y: box.bottom + 6, opener: event.currentTarget });
              }}>
              {REFINED ? <Lucide name="ellipsis" size={20} /> : <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true"><circle cx="3.5" cy="9" r="1.6" fill="currentColor" /><circle cx="9" cy="9" r="1.6" fill="currentColor" /><circle cx="14.5" cy="9" r="1.6" fill="currentColor" /></svg>}
            </button>
          ) : null}
        </header>
        {own && post.status === "awaiting_paid_answer" ? (
          // The check found it looks like paid promotion: a nudge, never a block (posting.md "Paid partnership").
          <div className="post-status post-paid-question" role="group" aria-label={t("composer.paidQuestion")} data-component="PostCard">
            <p><strong>{t("composer.paidQuestion")}</strong> {t("posts.paidCardNote")}</p>
            <div className="post-status-actions">
              <button type="button" className="button" disabled={answering} onClick={() => void answerPaid(true)}>{t("composer.paidYes")}</button>
              <button type="button" className="button" disabled={answering} onClick={() => void answerPaid(false)}>{t("common.no")}</button>
            </div>
          </div>
        ) : own && post.status && post.status !== "published" ? (
          <div className="post-status" data-status={post.status} role="note" data-component="PostCard">
            {post.statement && (post.status === "restricted" || post.status === "removed") ? <>
              {/* Only the author sees this; it never says who reported it (owner decision, 30 Nov 2026). */}
              <p className="post-hidden-notice" data-hidden-notice>
                <strong>{post.statement.category && post.statement.category !== "none"
                  ? t(post.status === "removed" ? "moderation.hiddenRemovedCategory" : "moderation.hiddenReportedCategory", { category: categoryLabel(post.statement.category) })
                  : t(post.status === "removed" ? "moderation.hiddenRemoved" : "moderation.hiddenReported")}</strong>
              </p>
              <StatementOfReasons statement={post.statement} noun="post" appeal={post.appeal?.status} appealDecidedAt={post.appeal?.decided_at}
                onAppeal={posts.appeal ? async () => { await posts.appeal!(post.id); } : undefined} />
            </> : post.statement && post.status === "held" ? (
              <StatementOfReasons statement={post.statement} noun="post" appeal={post.appeal?.status} appealDecidedAt={post.appeal?.decided_at}
                onAppeal={posts.appeal ? async () => { await posts.appeal!(post.id); } : undefined} />
            ) : <p>
              <strong>{t(post.status === "blocked" ? "posts.statusNotPublished" : post.status === "restricted" ? "posts.statusRestricted" : post.status === "removed" ? "posts.statusRemoved" : post.status === "pending_moderation" ? "posts.statusChecking" : "posts.statusHeld")}</strong>{" "}
              {post.moderationReason && post.status !== "held" && post.status !== "pending_moderation" ? <>{post.moderationReason}{" "}</> : null}
              {t(post.status === "held" || post.status === "pending_moderation" ? "posts.onlyYouUntilThen" : "posts.onlyYou")}{" "}
              <a href="/legal/guidelines" onClick={(event) => { event.preventDefault(); setDialog("guidelines"); }}>{t("composer.communityGuidelines")}</a>
            </p>}
          </div>
        ) : null}
        {/* Only the author: where this public post was cross-posted through Buffer. */}
        {clip && <PostAudioPlayer key={post.id} clip={clip} allowAutoplay={!props.sharedLink} covered={fullscreenRef.current !== null} onPlaying={setAudioPlaying} />}
        <p
          className="post-text"
          data-component="PostCard"
        >
          <Highlight text={reference?.text ?? gatherings.text} query={query} />
          {reference && <a className="post-reference" href={reference.url}>{t("posts.openOriginal")}</a>}
        </p>
        {unavailable ? (
          <div className="media-button post-media-pending post-media-unavailable" role="group" aria-label={t("posts.mediaUnavailable")} data-component="PostCard">
            <span className="post-media" data-component="PostCard" />
            <span className="post-media-unavailable-note" data-component="PostCard">
              <span>{t("posts.mediaUnavailable")}</span>
              <button type="button" className="post-media-retry" data-component="PostCard" onClick={() => retryRemoteMedia(post.id)}>
                {t("common.retry")}
              </button>
            </span>
          </div>
        ) : pending ? (
          <div className="media-button post-media-pending" role="img" aria-label={t("posts.a11yLoadingMedia")} data-component="PostCard">
            <span className="post-media" data-component="PostCard" />
          </div>
        ) : null}
        {attachments.length > 1 ? (
          <div className="post-attachments-grid" aria-label={t("posts.a11yPostMedia")}>
            {attachments.map((item, index) => {
              const video = item.kind === "video";
              const generated = mediaIsAi(post, index);
              return <MediaThumbnail
                key={index}
                aria-label={t(video ? (generated ? "chats.tileOpenVideoAi" : "chats.tileOpenVideo") : (generated ? "chats.tileOpenPhotoAi" : "chats.tileOpenPhoto"), { position: String(index + 1), total: String(attachments.length) })}
                onOpen={() => openMedia(index)}
                className="post-attachment-tile"
              >
                <img src={item.feed || item.thumbnail} alt="" loading="lazy" decoding="async" />
                {video && <span aria-hidden="true" className="play-symbol" data-component="PostCard">▶</span>}
                <MediaBadges ai={generated}>
                  {item.duration !== undefined && <span className="post-attachment-badge">{mediaDuration(item.duration)}</span>}
                </MediaBadges>
              </MediaThumbnail>;
            })}
          </div>
        ) : image || isVideo ? (
          <MediaThumbnail
            aria-label={t(isVideo ? (ai ? "posts.a11yOpenVideoFullscreenAi" : "posts.a11yOpenVideoFullscreen") : (ai ? "posts.a11yOpenPhotoFullscreenAi" : "posts.a11yOpenPhotoFullscreen"))}
            // A post opened by share link shows its media in the card only (no viewer with actions).
            onOpen={() => openMedia(0)}
            className="media-button"
            style={first ? { "--post-media-ratio": `${first.width} / ${first.height}` } as React.CSSProperties : undefined}
            data-component="PostCard"
          >
            <img
              src={feedImageSrc(post)}
              alt={post.imageAlt || t(isVideo ? "posts.altVideo" : "posts.altPhoto")}
              loading="lazy"
              decoding="async"
              data-media-placeholder={videoPlaceholderVisible ? "video" : undefined}
              className="post-media"
              style={first ? { aspectRatio: `${first.width} / ${first.height}`, ...(first.feed !== first.thumbnail ? { backgroundImage: `url("${first.thumbnail}")`, backgroundSize: "cover" } : {}) } : undefined}
              data-component="PostCard"
            />
            {isVideo && !videoPlaceholderVisible && <FeedVideo post={post} enabled={fullscreenRef.current === null} voicePlaying={audioPlaying} />}
            {isVideo && <span aria-hidden="true" className="play-symbol" data-component="PostCard">▶</span>}
            <MediaBadges ai={ai}>
              {first?.duration !== undefined ? <span className="post-attachment-badge">{mediaDuration(first.duration)}</span> : null}
            </MediaBadges>
          </MediaThumbnail>
        ) : null}
        {post.poll && !post.status && posts.poll && <PostPoll key={post.id} id={post.id} poll={post.poll}
          load={posts.poll} vote={guest || props.guestPublic || shared || asPublic ? undefined : posts.voteInPoll} />}
        {ai ? (
          <p className="ai" data-component="PostCard">
            <Icon name="ai" />{aiDisclosure(post, attachments.length, isVideo)}{" "}
            <span title={t("posts.aiInfo")} className="info" data-component="PostCard">?</span>
          </p>
        ) : null}
        {!!links.length && <div className="post-gathering-cards">
          {links.map((target) => {
            const mention = resolveGathering(target);
            const key = `${target.kind}:${target.id}`;
            return mention && (!shared || post.audience === "public")
              ? <MentionCard key={key} mention={mention} onOpen={() => void openPanel(target, { preserveParent: true })} />
              : <a className="post-reference" key={key} href={gatheringLink(target.kind, target.id)}>
                  {t(target.kind === "space" ? "posts.openCommunityReference" : target.kind === "event" ? "posts.openEventReference" : "posts.openProjectReference")}
                </a>;
          })}
        </div>}
        {shared ? null : <footer data-component="PostCard">
          <button
            aria-label={t(post.liked ? "posts.a11yUnlike" : "posts.a11yLike")}
            aria-pressed={post.liked}
            data-post-action="like"
            onClick={like}
            disabled={guest || props.guestPublic || liking}
            className={["icon-action", post.liked ? "liked" : ""]
              .filter(Boolean)
              .join(" ")}
            data-component="PostCard"
          >
            <span className="heart-wrap" data-component="PostCard">
              <span ref={burst} className="like-burst" aria-hidden="true" data-component="PostCard" />
              {REFINED ? <span ref={heart} className="heart-icon"><Lucide name="heart" size={23} filled={post.liked} /></span> : <svg ref={heart} className="heart" width="24" height="22" viewBox="0 0 24 22" aria-hidden="true" data-component="PostCard">
                <path d="M12 20.3 10.6 19C5.4 14.4 2 11.3 2 7.5A5.4 5.4 0 0 1 7.5 2c1.7 0 3.4.8 4.5 2.1A6 6 0 0 1 16.5 2 5.4 5.4 0 0 1 22 7.5c0 3.8-3.4 6.9-8.6 11.5L12 20.3Z" />
              </svg>}
            </span>
            <span ref={count} className="like-count" aria-hidden="true" data-component="PostCard">
              {REFINED && !post.likes ? null : post.likes}
            </span>
          </button>
          <button type="button" aria-expanded={panel === "comments"} aria-controls={panel === "comments" ? panelId : undefined}
            data-post-action="comments" onClick={() => toggle("comments")} className="counts" aria-label={REFINED ? [t("posts.commentsHeading"), post.comments.length ? commentLabel : ""].filter(Boolean).join(", ") : undefined} data-component="PostCard">
            {REFINED ? <><Lucide name="message-circle" size={23} />{post.comments.length ? <span>{post.comments.length}</span> : null}</> : <><Icon name="comment" width={16} height={16} />
            <span>{commentLabel}</span></>}
          </button>
          {shareable ? (
            <button type="button" aria-haspopup="dialog" aria-expanded={sharing}
              data-post-action="share" onClick={() => toggle("share")} className="icon-action post-share-action" aria-label={REFINED ? t("posts.share") : undefined} data-component="PostCard">
              {REFINED ? <Lucide name="share-2" size={23} /> : <><Icon name="share" width={18} height={18} /> {t("posts.share")}</>}
            </button>
          ) : null}
        </footer>}
        {sharing && <PostShare post={post} own={own} publicVisitor={props.guestPublic} onClose={() => setSharing(false)} />}
        {mountedPanel && (
          <div id={panelId} ref={revealRef} className="comments-reveal" data-panel={mountedPanel} data-open={open || undefined} data-component="PostCard" inert={!open}>
            <div data-component="PostCard">
              <PostComments post={post} guestPublic={props.guestPublic} dummy={dummy} onClose={() => toggle("comments")} />
            </div>
          </div>
        )}
      </article>
      {menu ? (
        <ActionsMenu label={t("posts.a11yPostOptions")} anchor={menu} opener={menu.opener} onClose={() => setMenu(null)}
          actions={[
            ...(canReadHistory ? [{ id: "history", icon: "history" as const, label: t("posts.editHistory"), run: () => setDialog("history") }] : []),
            ...(own && canManage ? [
              ...(posts.edit ? [{ id: "edit", icon: "edit" as const, label: t("posts.editTitle"), run: () => setDialog("edit") }] : []),
              ...(posts.setProfilePin && shareable ? [{ id: "profile-pin", icon: "pin" as const,
                label: post.profilePinnedAt ? t("posts.unpinProfile") : t("posts.pinProfile"), run: () => void setProfilePin() }] : []),
              // The stored photos and videos (no metadata but the AI marker); only the author.
              ...(attachments.length ? [{ id: "download", icon: "download" as const, label: attachments.some((m) => m.document) ? t("posts.downloadAttachments") : downloadLabel(attachments.map((m) => m.kind)), run: () => void downloadPostMedia(post).catch(() => notify(t("posts.downloadError"))) }] : []),
              ...(posts.setPaidPartnership ? [{ id: "paid", icon: "paid" as const, label: post.paidPartnership ? t("posts.paidRemove") : t("posts.paidMark"), run: () => void togglePaid() }] : []),
              ...(!post.poll && posts.changeAudience ? [{ id: "audience", icon: "audience" as const, label: t("posts.changeAudience"), run: () => setDialog("audience") }] : []),
              ...(post.sharedByLink && post.audience !== "public" && posts.stopSharing ? [{ id: "stop-sharing", icon: "unlink" as const, label: t("posts.stopSharingLink"), run: () => setDialog("stop") }] : []),
              { id: "delete", icon: "delete" as const, label: t("posts.deletePost"), danger: true, run: () => setDialog("delete") },
            ]
            : canManage ? [{ id: "report", icon: "report" as const, label: t("posts.reportPost"), danger: true, run: () => setDialog("report") }] : []),
          ]} />
      ) : null}
      {dialog === "report" && <PostReport post={post} authorName={postAuthorName(author, post, shared, own)}
        onClose={() => setDialog("")} />}
      {dialog === "history" && getEditHistory && (
        <PostEditHistory post={post} getHistory={getEditHistory} onClose={() => setDialog("")} />
      )}
      {dialog === "edit" && posts.edit ? (
        <PostEditDialog post={post} onClose={() => setDialog("")}
          onAppeal={posts.appeal ? async () => { await posts.appeal!(post.id); } : undefined}
          onSave={async (changes) => {
            const result = await posts.edit!(post, changes);
            if (result.applied) notify(t("posts.editUpdated"));
            return result;
          }} />
      ) : null}
      {dialog === "delete" ? (
        <Modal className="report-dialog" aria-label={t("posts.deletePost")} onClose={() => setDialog("")} data-component="ReportDialog">
          <h2>{t("posts.deletePostTitle")}</h2>
          <p className="report-disclosure">{t("posts.deletePostBody")}</p>
          <div className="report-actions">
            <button type="button" className="button" onClick={() => setDialog("")} disabled={deleting}>{t("posts.keepPost")}</button>
            <button type="button" className="button primary" disabled={deleting} onClick={async () => {
              setDeleting(true);
              try {
                await posts.remove!(post);
                setDialog("");
                notify(t("posts.postDeleted"));
              } catch {
                notify(t("posts.deletePostError"));
              } finally {
                setDeleting(false);
              }
            }}>{t(deleting ? "posts.deleting" : "posts.deletePost")}</button>
          </div>
        </Modal>
      ) : null}
      {dialog === "details" && <PostDetails post={post} own={own && !asPublic} onClose={() => setDialog("")}
        onChange={own && !asPublic && !post.poll && posts.changeAudience ? () => setDialog("audience") : undefined} />}
      {dialog === "audience" ? (
        <PostAudienceDialog post={post} onClose={() => setDialog("")}
          onChange={async (audience) => {
            const result = await posts.changeAudience!(post, audience);
            if (result.status !== "blocked") {
              // A new version has a new key: links made earlier in this session no longer open it.
              forgetSessionLink(post.id);
              post.audience = audience;
              if (audience === "public") delete post.sharedByLink;
              saveDemo();
            }
            notify(audienceChangeResult(result, audience));
          }} />
      ) : null}
      {dialog === "stop" ? <StopSharingDialog post={post} onClose={() => setDialog("")} /> : null}
      {dialog === "guidelines" ? <LegalDialog doc="guidelines" onClose={() => setDialog("")} /> : null}
      {fullscreenRef.current !== null ? (
        <>
          <PostMediaViewer
            post={post}
            initialAttachment={fullscreenRef.current}
            author={props.author}
            guestPublic={props.guestPublic}
            dummy={dummy}
            onAuthor={onAuthor}
            onClose={() => (fullscreenRef.current = null)}
          ></PostMediaViewer>
        </>
      ) : null}
    </>
  );
}

/** Stop every share link of one's own post; the post is re-encrypted with a new key. */
export function StopSharingDialog({ post, onClose, onStopped }: { post: Post; onClose: () => void; onStopped?: () => void }) {
  const [stopping, setStopping] = useState(false);
  return (
    <Modal className="report-dialog" aria-label={t("posts.stopSharingLink")} onClose={onClose} data-component="ReportDialog">
      <h2>{t("posts.stopSharingTitle")}</h2>
      <p className="report-disclosure">{t("posts.stopSharingBody")}</p>
      <div className="report-actions">
        <button type="button" className="button" onClick={onClose} disabled={stopping}>{t("posts.keepSharing")}</button>
        <button type="button" className="button primary" disabled={stopping} onClick={async () => {
          setStopping(true);
          try {
            await backend().posts.stopSharing!(post);
            forgetSessionLink(post.id);
            delete post.sharedByLink;
            saveDemo();
            onStopped?.();
            onClose();
            notify(t("posts.stoppedSharing"));
          } catch {
            notify(t("posts.stopSharingError"));
            setStopping(false);
          }
        }}>{t(stopping ? "posts.stopping" : "posts.stopSharing")}</button>
      </div>
    </Modal>
  );
}

/** The image a feed card shows (the feed size, or the thumb until it is ready). */
export function feedImageSrc(post: Post): string {
  const first = postMedia(post)[0];
  const image = first ? first.feed || first.thumbnail : post.image;
  const shape = (first ? first.height > first.width : post.mediaLayout === "portrait") ? "portrait" : "landscape";
  return image ? pictureSrc(`post/${post.id}`, image, shape) : picturePlaceholder(`post/${post.id}`, shape);
}

function centerPostPanel(element: HTMLElement) {
  let scroll = element.parentElement;
  while (scroll && scroll !== document.body) {
    if (/auto|scroll/.test(getComputedStyle(scroll).overflowY) && scroll.scrollHeight > scroll.clientHeight + 1) break;
    scroll = scroll.parentElement;
  }
  const root = !scroll || scroll === document.body;
  const host = root ? document.scrollingElement : scroll;
  if (!host) return;
  const bounds = root ? { top: 0, bottom: window.innerHeight, left: 0, right: window.innerWidth } : host.getBoundingClientRect();
  let top = Math.max(0, bounds.top);
  let bottom = Math.min(window.innerHeight, bounds.bottom);
  const shell = element.closest(".app-shell") ?? document.querySelector(".app-shell");
  for (const [selector, edge] of [[".app-header", "top"], [".bottom-nav", "bottom"]] as const) {
    const chrome = shell?.querySelector(selector);
    const box = chrome?.getBoundingClientRect();
    if (!box?.height || box.left >= bounds.right || box.right <= bounds.left || getComputedStyle(chrome!).visibility === "hidden") continue;
    if (edge === "top" && box.top <= top + 8 && box.bottom > top) top = box.bottom;
    if (edge === "bottom" && box.top > top && box.bottom >= bottom - 60) bottom = Math.min(bottom, box.top);
  }
  const panel = element.getBoundingClientRect();
  host.scrollTo({
    top: host.scrollTop + (panel.top + panel.bottom - top - bottom) / 2,
    behavior: reducedMotion() ? "instant" : "smooth",
  });
}

const AUDIENCE_LABEL: Record<Post["audience"], PlainKey> = {
  public: "posts.audienceLabelPublic",
  met: "posts.audienceLabelMet",
  close: "posts.audienceLabelClose",
};

function LinkIcon() {
  return (
    <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round">
      <path d="M7.5 10.5a3 3 0 0 0 4.2 0l2.6-2.6a3 3 0 0 0-4.2-4.2l-1 1" /><path d="M10.5 7.5a3 3 0 0 0-4.2 0l-2.6 2.6a3 3 0 0 0 4.2 4.2l1-1" />
    </svg>
  );
}
