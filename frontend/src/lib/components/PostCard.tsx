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
import { pendingMediaCount, postMedia } from "#lib/demo-post-store";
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
import CrosspostStatus, { CrosspostLinks } from "./CrosspostStatus";
import { crosspostResults } from "#lib/crosspost";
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
  const isVideo = first?.kind === "video" || !!post.video;
  // Cards show the feed size; the thumb underneath is the blur-up while it loads.
  const image = first ? first.feed || first.thumbnail : post.image;
  const portrait = first ? first.height > first.width : post.mediaLayout === "portrait";
  const shape = portrait ? "portrait" : "landscape";
  // A real post whose thumbs are still decrypting keeps a media box, so nothing jumps later.
  const pending = !first && !post.image && !post.video && pendingMediaCount(post) > 0;
  const ai = postHasAi(post);
  const videoPlaceholderVisible = !!post.video && videoOff(post.video);
  const heart = useRef<SVGSVGElement>(null);
  const burst = useRef<HTMLSpanElement>(null);
  const count = useRef<HTMLSpanElement>(null);
  const [liking, setLiking] = useState(false);
  const [menu, setMenu] = useState<{ x: number; y: number; opener: HTMLElement } | null>(null);
  const [dialog, setDialog] = useState<"" | "report" | "delete" | "guidelines" | "audience" | "stop" | "edit" | "history">("");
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
  const posts = backend().posts;
  // Demo filler (demo-filler.ts): likes stay on this device, nothing else is sent.
  const dummy = !!props.dummy || !!post.dummy;
  const canManage = !shared && !props.guestPublic && !dummy && !!(own ? posts.remove : posts.report);
  const canReadHistory = !shared && !dummy && !!post.editedAt && !!posts.editHistory &&
    (!post.status || post.status === "published");
  const shareable = !dummy && (!post.status || post.status === "published");
  async function setProfilePin() {
    try {
      const at = await posts.setProfilePin!(post.id, !post.profilePinnedAt);
      post.profilePinnedAt = at ?? undefined;
      saveDemo();
      notify(at ? "Pinned to your profile." : "Unpinned from your profile.");
    } catch {
      notify("Couldn’t update your profile pin. Try again.");
    }
  }
  async function togglePaid() {
    const next = !post.paidPartnership;
    try {
      await posts.setPaidPartnership!(post.id, next);
      post.paidPartnership = next;
      saveDemo();
      notify(next ? "Marked as a paid partnership." : "Paid partnership label removed.");
    } catch {
      notify("Couldn’t change the label. Try again.");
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
      notify(result.status === "held" ? "Thanks. Your post is waiting for review." : "Post shared.");
    } catch {
      notify("Couldn’t send your answer. Try again.");
    } finally {
      setAnswering(false);
    }
  }
  function like() {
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

  const [panel, setPanel] = useState<"comments" | "share" | null>(startsWithComments ? "comments" : null);
  const [mountedPanel, setMountedPanel] = useState(panel);
  const centerOnOpen = useRef(false);
  const revealRef = useRef<HTMLDivElement>(null);
  const panelId = useId();
  const open = panel !== null;
  const names = [...new Set(post.comments.map(({ author }) => author))];
  const visibleNames = names.slice(0, 2);
  if (names.length > 2) visibleNames.push(`${names.length - 2} more`);
  const commentLabel = post.comments.length
    ? `${post.comments.length} · ${new Intl.ListFormat(undefined, { type: "conjunction" }).format(visibleNames)}`
    : "Comment";

  function toggle(next: "comments" | "share") {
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
        data-component="PostCard"
      >
        <header data-component="PostCard">
          <div className="post-head-row" data-component="PostCard">
          {/* The picture and name are one tap target of their own: the author's profile on its
              Posts tab, never the post (owner request, 6 Dec 2026). */}
          <Author
            onClick={props.guestPublic ? undefined : () => onAuthor(author.id)}
            className={["author"].filter(Boolean).join(" ")}
            aria-label={props.guestPublic ? undefined : own ? "Open your profile" : `Open ${postAuthorName(author, post, shared, own)}’s profile`}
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
                {post.editedAt ? <span className="post-edited" data-edited title={`Edited ${new Date(post.editedAt).toLocaleString("en-GB", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" })}`}
                  data-component="PostCard">· edited </span> : null}
                {post.location ? (
                  <span className="post-location" title={shared ? `Shared from: ${locationText(post.location)}` : `Show ${locationText(post.location)} on the map`}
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
                aria-label={`${AUDIENCE_LABEL[post.audience]}${posts.changeAudience ? ". Change who can see this" : ""}`}
                title={AUDIENCE_LABEL[post.audience]} data-component="PostCard"
                onClick={posts.changeAudience ? () => setDialog("audience") : undefined}>
                <AudienceIcon kind={post.audience} />
              </button>
              {post.sharedByLink && post.audience !== "public" ? (
                <button type="button" className="post-link-icon" data-shared-by-link data-post-action="link"
                  aria-label="Shared by link. Manage the link" title="Anyone with the link can read this post" data-component="PostCard"
                  onClick={() => { if (panel !== "share") toggle("share"); }}>
                  <LinkIcon />
                </button>
              ) : null}
            </span>
          ) : !shared ? <span className="post-audience-icon" data-audience={post.audience} role="img"
            aria-label={AUDIENCE_LABEL[post.audience]} title={AUDIENCE_LABEL[post.audience]}><AudienceIcon kind={post.audience} /></span> : null}
          </div>
          {post.paidPartnership ? <p className="post-paid-label" data-paid-partnership data-component="PostCard">Paid partnership</p> : null}
          {post.location && !shared ? (
            // The place inside the author button opens the map by pointer; this is the same for keyboards and screen readers.
            <button type="button" className="post-location-button" data-component="PostCard" onClick={openLocation}>
              Show {locationText(post.location)} on the map
            </button>
          ) : null}
          {dummy ? <DummyLabel /> : null}
          {canManage || canReadHistory ? (
            <button type="button" className="post-options" aria-label="Post options" aria-haspopup="menu" aria-expanded={!!menu}
              data-post-action="options" data-component="PostCard"
              onClick={(event) => {
                const box = event.currentTarget.getBoundingClientRect();
                setMenu(menu ? null : { x: box.right, y: box.bottom + 6, opener: event.currentTarget });
              }}>
              <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true"><circle cx="3.5" cy="9" r="1.6" fill="currentColor" /><circle cx="9" cy="9" r="1.6" fill="currentColor" /><circle cx="14.5" cy="9" r="1.6" fill="currentColor" /></svg>
            </button>
          ) : null}
        </header>
        {own && post.status === "awaiting_paid_answer" ? (
          // The check found it looks like paid promotion: a nudge, never a block (posting.md "Paid partnership").
          <div className="post-status post-paid-question" role="group" aria-label="Is this a paid partnership or ad?" data-component="PostCard">
            <p><strong>Is this a paid partnership or ad?</strong> Only you can see this post until you answer.</p>
            <div className="post-status-actions">
              <button type="button" className="button" disabled={answering} onClick={() => void answerPaid(true)}>Yes, add the label</button>
              <button type="button" className="button" disabled={answering} onClick={() => void answerPaid(false)}>No</button>
            </div>
          </div>
        ) : own && post.status && post.status !== "published" ? (
          <div className="post-status" data-status={post.status} role="note" data-component="PostCard">
            {post.statement && (post.status === "restricted" || post.status === "removed") ? <>
              {/* Only the author sees this; it never says who reported it (owner decision, 30 Nov 2026). */}
              <p className="post-hidden-notice" data-hidden-notice>
                <strong>{post.status === "removed" ? "Hidden: a reviewer found that this post breaks the community guidelines" : "Hidden: this post was reported and breaks the community guidelines"}{post.statement.category && post.statement.category !== "none" ? `: ${categoryLabel(post.statement.category)}` : ""}</strong>
              </p>
              <StatementOfReasons statement={post.statement} noun="post" appeal={post.appeal?.status} appealDecidedAt={post.appeal?.decided_at}
                onAppeal={posts.appeal ? async () => { await posts.appeal!(post.id); } : undefined} />
            </> : post.statement && post.status === "held" ? (
              <StatementOfReasons statement={post.statement} noun="post" appeal={post.appeal?.status} appealDecidedAt={post.appeal?.decided_at}
                onAppeal={posts.appeal ? async () => { await posts.appeal!(post.id); } : undefined} />
            ) : <p>
              <strong>{post.status === "blocked" ? "Not published." : post.status === "restricted" ? "Hidden while a person reviews a report." : post.status === "removed" ? "Removed by a reviewer." : post.status === "pending_moderation" ? "Being checked." : "Waiting for a person to review it."}</strong>{" "}
              {post.moderationReason && post.status !== "held" && post.status !== "pending_moderation" ? `${post.moderationReason} ` : ""}
              {post.status === "held" || post.status === "pending_moderation" ? "Only you can see it until then. " : "Only you can see it. "}
              <a href="/legal/guidelines" onClick={(event) => { event.preventDefault(); setDialog("guidelines"); }}>Community Guidelines</a>
            </p>}
          </div>
        ) : null}
        {/* Only the author: where this public post was cross-posted through Buffer. */}
        {own && post.audience === "public" && (crosspostResults[post.id] ?? post.crossposts)?.length
          ? <CrosspostStatus postId={post.id} rows={post.crossposts ?? []} />
          : post.crosspostLinks ? <CrosspostLinks links={post.crosspostLinks} /> : null}
        <p
          className={["post-text"].filter(Boolean).join(" ")}
          data-component="PostCard"
        >
          <Highlight text={reference?.text ?? gatherings.text} query={query} />
          {reference && <a className="post-reference" href={reference.url}>Open original</a>}
        </p>
        {pending ? (
          <div className="media-button post-media-pending" role="img" aria-label="Loading media" data-component="PostCard">
            <span className="post-media" data-component="PostCard" />
          </div>
        ) : null}
        {attachments.length > 1 ? (
          <div className="post-attachments-grid" aria-label="Post photos and videos">
            {attachments.map((item, index) => {
              const video = item.kind === "video";
              const generated = mediaIsAi(post, index);
              return <MediaThumbnail
                key={index}
                aria-label={`Open ${video ? "video" : "photo"} ${index + 1} of ${attachments.length}`}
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
            aria-label={`${isVideo ? "Open video fullscreen" : "Open photo fullscreen"}${ai ? ", AI generated" : ""}`}
            // A post opened by share link shows its media in the card only (no viewer with actions).
            onOpen={() => openMedia(0)}
            className="media-button"
            style={first ? { "--post-media-ratio": `${first.width} / ${first.height}` } as React.CSSProperties : undefined}
            data-component="PostCard"
          >
            <img
              src={feedImageSrc(post)}
              alt={post.imageAlt || (isVideo ? "Video shared with the post" : "Photo shared with the post")}
              loading="lazy"
              decoding="async"
              data-media-placeholder={videoPlaceholderVisible ? "video" : undefined}
              className="post-media"
              style={first ? { aspectRatio: `${first.width} / ${first.height}`, ...(first.feed !== first.thumbnail ? { backgroundImage: `url("${first.thumbnail}")`, backgroundSize: "cover" } : {}) } : undefined}
              data-component="PostCard"
            />
            {isVideo && !videoPlaceholderVisible && <FeedVideo post={post} enabled={fullscreenRef.current === null} />}
            {isVideo && <span aria-hidden="true" className="play-symbol" data-component="PostCard">▶</span>}
            <MediaBadges ai={ai}>
              {first?.duration !== undefined ? <span className="post-attachment-badge">{mediaDuration(first.duration)}</span> : null}
            </MediaBadges>
          </MediaThumbnail>
        ) : null}
        {ai ? (
          <p className="ai" data-component="PostCard">
            <Icon name="ai" />{aiDisclosure(post, attachments.length, isVideo)}{" "}
            <span title="This media is labelled as generated with AI." className="info" data-component="PostCard">?</span>
          </p>
        ) : null}
        {!!links.length && <div className="post-gathering-cards">
          {links.map((target) => {
            const mention = resolveGathering(target);
            const key = `${target.kind}:${target.id}`;
            return mention && (!shared || post.audience === "public")
              ? <MentionCard key={key} mention={mention} onOpen={() => void openPanel(target, { preserveParent: true })} />
              : <a className="post-reference" key={key} href={gatheringLink(target.kind, target.id)}>
                  Open {target.kind === "space" ? "community" : target.kind}
                </a>;
          })}
        </div>}
        {shared ? null : <footer data-component="PostCard">
          <button
            aria-label={post.liked ? "Unlike post" : "Like post"}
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
              <svg ref={heart} className="heart" width="24" height="22" viewBox="0 0 24 22" aria-hidden="true" data-component="PostCard">
                <path d="M12 20.3 10.6 19C5.4 14.4 2 11.3 2 7.5A5.4 5.4 0 0 1 7.5 2c1.7 0 3.4.8 4.5 2.1A6 6 0 0 1 16.5 2 5.4 5.4 0 0 1 22 7.5c0 3.8-3.4 6.9-8.6 11.5L12 20.3Z" />
              </svg>
            </span>
            <span ref={count} className="like-count" aria-hidden="true" data-component="PostCard">
              {post.likes}
            </span>
          </button>
          <button type="button" aria-expanded={panel === "comments"} aria-controls={panel === "comments" ? panelId : undefined}
            data-post-action="comments" onClick={() => toggle("comments")} className="counts" data-component="PostCard">
            <Icon name="comment" width={16} height={16} />
            <span>{commentLabel}</span>
          </button>
          {shareable ? (
            <button type="button" aria-expanded={panel === "share"} aria-controls={panel === "share" ? panelId : undefined}
              data-post-action="share" onClick={() => toggle("share")} className="icon-action post-share-action" data-component="PostCard">
              <Icon name="share" width={18} height={18} /> Share
            </button>
          ) : null}
        </footer>}
        {mountedPanel && (
          <div id={panelId} ref={revealRef} className="comments-reveal" data-panel={mountedPanel} data-open={open || undefined} data-component="PostCard" inert={!open}>
            <div data-component="PostCard">
              {mountedPanel === "comments" ? <PostComments post={post} guestPublic={props.guestPublic} dummy={dummy} /> : <PostShare post={post} own={own} publicVisitor={props.guestPublic} />}
            </div>
          </div>
        )}
      </article>
      {menu ? (
        <ActionsMenu label="Post options" anchor={menu} opener={menu.opener} onClose={() => setMenu(null)}
          actions={[
            ...(canReadHistory ? [{ id: "history", label: "Edit history", run: () => setDialog("history") }] : []),
            ...(own && canManage ? [
              ...(posts.edit ? [{ id: "edit", label: "Edit post", run: () => setDialog("edit") }] : []),
              ...(posts.setProfilePin && shareable ? [{ id: "profile-pin",
                label: post.profilePinnedAt ? "Unpin from profile" : "Pin to profile", run: () => void setProfilePin() }] : []),
              // The stored photos and videos (no metadata but the AI marker); only the author.
              ...(attachments.length ? [{ id: "download", label: attachments.some((m) => m.document) ? "Download attachments" : downloadLabel(attachments.map((m) => m.kind)), run: () => void downloadPostMedia(post).catch(() => notify("Couldn’t download. Try again.")) }] : []),
              ...(posts.setPaidPartnership ? [{ id: "paid", label: post.paidPartnership ? "Remove paid partnership label" : "Mark as paid partnership", run: () => void togglePaid() }] : []),
              ...(posts.changeAudience ? [{ id: "audience", label: "Change who can see this", run: () => setDialog("audience") }] : []),
              ...(post.sharedByLink && post.audience !== "public" && posts.stopSharing ? [{ id: "stop-sharing", label: "Stop sharing link", run: () => setDialog("stop") }] : []),
              { id: "delete", label: "Delete post", danger: true, run: () => setDialog("delete") },
            ]
            : canManage ? [{ id: "report", label: "Report post", danger: true, run: () => setDialog("report") }] : []),
          ]} />
      ) : null}
      {dialog === "report" && <PostReport post={post} authorName={postAuthorName(author, post, shared, own)}
        onClose={() => setDialog("")} />}
      {dialog === "history" && posts.editHistory && (
        <PostEditHistory post={post} getHistory={posts.editHistory} onClose={() => setDialog("")} />
      )}
      {dialog === "edit" && posts.edit ? (
        <PostEditDialog post={post} onClose={() => setDialog("")}
          onAppeal={posts.appeal ? async () => { await posts.appeal!(post.id); } : undefined}
          onSave={async (changes) => {
            const result = await posts.edit!(post, changes);
            if (result.applied) notify("Post updated.");
            return result;
          }} />
      ) : null}
      {dialog === "delete" ? (
        <Modal className="report-dialog" aria-label="Delete post" onClose={() => setDialog("")} data-component="ReportDialog">
          <h2>Delete this post?</h2>
          <p className="report-disclosure">It’s removed for everyone, with its photos and videos. People who already saw it may have kept a copy.</p>
          <div className="report-actions">
            <button type="button" className="button" onClick={() => setDialog("")} disabled={deleting}>Keep post</button>
            <button type="button" className="button primary" disabled={deleting} onClick={async () => {
              setDeleting(true);
              try {
                await posts.remove!(post);
                setDialog("");
                notify("Post deleted.");
              } catch {
                notify("Couldn’t delete the post. Try again.");
              } finally {
                setDeleting(false);
              }
            }}>{deleting ? "Deleting…" : "Delete post"}</button>
          </div>
        </Modal>
      ) : null}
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
    <Modal className="report-dialog" aria-label="Stop sharing link" onClose={onClose} data-component="ReportDialog">
      <h2>Stop sharing this post by link?</h2>
      <p className="report-disclosure">Every link to this post stops working. Your post is encrypted again with a new key: the people who can see it keep it, but nobody can open it from an old link. People who opened it before may have kept a copy.</p>
      <div className="report-actions">
        <button type="button" className="button" onClick={onClose} disabled={stopping}>Keep sharing</button>
        <button type="button" className="button primary" disabled={stopping} onClick={async () => {
          setStopping(true);
          try {
            await backend().posts.stopSharing!(post);
            forgetSessionLink(post.id);
            delete post.sharedByLink;
            saveDemo();
            onStopped?.();
            onClose();
            notify("Stopped sharing. Old links no longer work.");
          } catch {
            notify("Couldn’t stop sharing. Try again.");
            setStopping(false);
          }
        }}>{stopping ? "Stopping…" : "Stop sharing"}</button>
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

const AUDIENCE_LABEL: Record<Post["audience"], string> = {
  public: "Public: anyone can see it",
  met: "People you have met",
  close: "Close friends",
};

function LinkIcon() {
  return (
    <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round">
      <path d="M7.5 10.5a3 3 0 0 0 4.2 0l2.6-2.6a3 3 0 0 0-4.2-4.2l-1 1" /><path d="M10.5 7.5a3 3 0 0 0-4.2 0l-2.6 2.6a3 3 0 0 0 4.2 4.2l1-1" />
    </svg>
  );
}
