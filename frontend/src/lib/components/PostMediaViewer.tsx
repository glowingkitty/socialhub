import { refusedInLockdown } from "#lib/lockdown";
import PostAudioPlayer from "./PostAudioPlayer";
import { pauseHeld } from "#lib/voice-playback";
import { pauseChatSpeech } from "#lib/chat-speech";
import PostDetails, { hasExternalPosts } from "./PostDetails";
import { postGatherings } from "#lib/post-gatherings";
import { savePostFile } from "#lib/post-download";
import { formatBytes } from "#lib/chat-files";
import DummyLabel from "./DummyLabel";
import AudienceIcon from "./AudienceIcon";
import { formatPostTime, postCreatedAt, usePostClock } from "#lib/post-time";
import { Highlight } from "#lib/search";
import { loadFullMedia, postAudio, postMedia, type PostMediaView } from "#lib/demo-post-store";
import {
  useEffect,
  useId,
  useLayoutEffect,
  useRef,
  useState,
  type KeyboardEvent,
  type ReactNode,
  type RefObject,
  type CSSProperties,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { easeInOut, fadeDuration, reducedMotion, smallDuration } from "#lib/motion";
import type { Person, Post } from "#lib/types";
import { demo, notify, personById, saveDemo } from "#lib/demo";
import { backend } from "#lib/backend";
import { useGuestAccount } from "#lib/backend/guest";
import { postAuthorName } from "#lib/display-name";
import { avatarSrc, pictureSrc, videoOff, videoPlaceholder } from "#lib/media";
import type { TranscriptWord } from "#lib/whistle/engine";
import Icon from "./Icon";
import { AiLabel } from "./MediaBadges";
import { mediaIsAi } from "#lib/post-ai";
import PostComments from "./PostComments";
import PostShare from "./PostShare";
import ActionsMenu from "./ActionsMenu";
import PostReport from "./PostReport";
import { animateLike, HEART_PATH } from "./like-motion";
import { useViewerGestures } from "./viewer-gestures";
import "./PostMediaViewer.css";
import { REFINED } from "#lib/refined";
import { usePictureTint } from "#lib/picture-tint";
import { locationText } from "#lib/post-location";
import Lucide from "./Lucide";
import { t } from "#lib/i18n";

/**
 * Composer attachments before posting (draft mode): the same viewer and gestures, without likes,
 * comments or the author; photos get an Edit action (PhotoEditor).
 */
export interface DraftViewerMedia {
  items: readonly PostMediaView[];
  /** The attachment shown first. */
  index: number;
  /** Photos only: open the editor for the attachment at this position. */
  onEdit?: (index: number) => void;
  /** Positions whose edits are still being applied. */
  busy?: readonly number[];
}

interface Props {
  dummy?: boolean;
  draft?: DraftViewerMedia;
  initialAttachment?: number;
  post: Post;
  author?: Person;
  guestPublic?: boolean;
  query?: string;
  onAuthor: (id: string) => void;
  onClose: () => void;
  previousPost?: Post;
  nextPost?: Post;
  onPrevious?: () => void;
  onNext?: () => void;
  /** Swiping past the last item: the viewer closes (eased) and this runs, e.g. to show the break below. */
  onEnd?: () => void;
  onViewPost?: () => void;
}
interface ItemProps extends Props {
  dismiss: (after?: () => void, pointer?: boolean) => void;
  neighbors: { previous?: string; next?: string };
  scroll: { time: number; delta: number; used: boolean };
  /** Reached by swiping from another item: the overlays fade in instead of popping. */
  entering?: boolean;
  attachment?: PostMediaView;
  /** The attachment's position in the post (AI labels are per media). */
  position: number;
  focused: boolean;
  setFocused: (update: (hidden: boolean) => boolean) => void;
}
const volumePreference = "socialhub-video-muted";
const seekSeconds = 5;

function preferredMuted() {
  try {
    return localStorage.getItem(volumePreference) !== "false";
  } catch {
    return true;
  }
}

function videoTime(seconds: number) {
  const total = Math.floor(seconds);
  const minutes = Math.floor(total / 60);
  return `${minutes}:${String(total % 60).padStart(2, "0")}`;
}

export default function PostMediaViewer(props: Props) {
  const surface = useRef<HTMLDivElement>(null);
  const closing = useRef(false);
  const direction = useRef(0);
  const scroll = useRef({ time: -Infinity, delta: 0, used: false }).current;
  const opener = useRef(document.activeElement);
  const [selection, select] = useState({ postId: props.post.id, index: props.draft?.index ?? props.initialAttachment ?? 0 });
  // Hidden controls stay hidden while moving to the next or previous item, until a tap shows them.
  const [chromeHidden, setChromeHidden] = useState(false);
  const attachments = props.draft?.items ?? postMedia(props.post);
  const last = Math.max(0, attachments.length - 1);
  const index = selection.postId === props.post.id ? Math.min(selection.index, last) : direction.current < 0 ? last : 0;

  function suppressRestoredPointerRing() {
    const button = opener.current;
    if (!(button instanceof HTMLButtonElement) || !button.matches(".post-grid-tile, .media-button")) return;
    const controller = new AbortController();
    const clear = () => {
      delete button.dataset.pointerRestored;
      controller.abort();
    };
    button.dataset.pointerRestored = "true";
    button.addEventListener("blur", clear, { once: true, signal: controller.signal });
    document.addEventListener("keydown", clear, { capture: true, once: true, signal: controller.signal });
    document.addEventListener("pointerdown", clear, { capture: true, once: true, signal: controller.signal });
  }

  function dismiss(after?: () => void, pointer = false) {
    if (closing.current) return;
    closing.current = true;
    const finish = () => {
      if (pointer) suppressRestoredPointerRing();
      props.onClose();
      after?.();
    };
    const dialog = surface.current?.closest("dialog");
    if (!dialog) { finish(); return; }
    const reduced = reducedMotion();
    const animation = dialog.animate(
      reduced ? [{ opacity: 1 }, { opacity: 0 }] : [{ opacity: 1, scale: 1 }, { opacity: 0, scale: 0.97 }],
      { duration: reduced ? fadeDuration : smallDuration, easing: easeInOut, fill: "forwards" },
    );
    animation.finished.then(finish, finish);
  }

  const navigate = (offset: number, onNavigate: (() => void) | undefined) => onNavigate && (() => {
    direction.current = offset;
    onNavigate();
  });
  const browse = (offset: number, adjacent: (() => void) | undefined) => {
    const next = index + offset;
    if (next >= 0 && next < attachments.length) {
      return navigate(offset, () => select({ postId: props.post.id, index: next }));
    }
    return navigate(offset, adjacent && (() => {
      select({ postId: "", index: 0 });
      adjacent();
    }));
  };

  function preview(offset: number, adjacent?: Post) {
    const next = index + offset;
    const withinPost = next >= 0 && next < attachments.length;
    const target = withinPost ? props.post : adjacent;
    if (!target) return undefined;
    const media = withinPost ? attachments : postMedia(target);
    const attachment = withinPost ? media[next] : offset < 0 ? media.at(-1) : media[0];
    const shape = target.mediaLayout === "portrait" ? "portrait" : "landscape";
    const key = "post/" + target.id;
    return attachment?.thumbnail ?? attachment?.source ??
      (target.image ? pictureSrc(key, target.image, shape) : target.video ? videoPlaceholder(key, shape) : undefined);
  }

  return (
    <Modal
      aria-label={t(props.draft ? "posts.a11yAttachmentPreview" : "posts.a11yFullscreenMedia")}
      onClose={() => dismiss()}
      animateOpening={false}
      className="media-viewer"
      data-component="PostMediaViewer"
    >
      <div ref={surface} className="viewer-surface">
        {props.dummy ? <DummyLabel overlay /> : null}
        <ViewerItem
          key={`${props.post.id}:${index}`}
          {...props}
          entering={direction.current !== 0}
          attachment={attachments[index]}
          position={index}
          neighbors={{ previous: preview(-1, props.previousPost), next: preview(1, props.nextPost) }}
          scroll={scroll}
          dismiss={dismiss}
          focused={chromeHidden}
          setFocused={setChromeHidden}
          onPrevious={browse(-1, props.onPrevious)}
          onNext={browse(1, props.onNext)}
        />
      </div>
    </Modal>
  );
}

function ViewerItem({ post, author: suppliedAuthor, guestPublic, query, onAuthor, onPrevious, onNext, onEnd, onViewPost, dismiss, neighbors, scroll, attachment, position, focused, setFocused, dummy, draft, entering }: ItemProps) {
  const now = usePostClock();
  const created = postCreatedAt(post);
  useStore();
  const author = suppliedAuthor ?? personById(post.authorId);
  const shape = post.mediaLayout === "portrait" ? "portrait" : "landscape";
  const clip = attachment?.kind === "video" ? attachment.source || undefined : post.video && !videoOff(post.video) ? post.video : undefined;
  // The full photo or the video loads only now; the feed size stays underneath until it is ready.
  useEffect(() => { if (attachment && !draft) void loadFullMedia(post.id); }, [post.id, attachment, draft]);
  const audio = draft ? undefined : postAudio(post.id);
  const caption = postGatherings(post.text).text.trim();
  const captionId = useId();
  const video = useRef<HTMLVideoElement>(null);
  // The post's clip and its video together: the video plays on, quieter, like in the feed.
  const [clipPlaying, setClipPlaying] = useState(false);
  useEffect(() => {
    const element = video.current;
    if (!element) return;
    element.volume = clipPlaying ? 0.15 : 1;
    // Some mobile browsers ignore element volume: silence the video for the clip there.
    if (clipPlaying && element.volume > 0.16) element.muted = true;
  }, [clipPlaying]);
  const [panel, setPanel] = useState<"comments" | null>(null);
  const [sharing, setSharing] = useState(false);
  const drawerOpen = panel !== null;
  const [options, setOptions] = useState<{ x: number; y: number; opener: HTMLElement }>();
  const [report, setReport] = useState(false);
  const [details, setDetails] = useState(false);
  const own = post.authorId === demo.me.id;
  // The comments drawer stays mounted while it slides out (owner, 29 Nov 2026: ease in and out).
  const [drawerShown, setDrawerShown] = useState<typeof panel>(null);
  const drawer = useRef<HTMLElement>(null);
  const [captionOpen, setCaptionOpen] = useState(false);
  // "Show full text" only when the caption is really cut after two lines (measured, also on resize).
  const preview = useRef<HTMLParagraphElement>(null);
  const [truncated, setTruncated] = useState(false);
  // A video shows its poster until its first frame is ready, then fades in (no size jump).
  const [videoReady, setVideoReady] = useState(false);
  const [muted, setMuted] = useState(preferredMuted);
  const [playing, setPlaying] = useState(false);
  const [sessionTime, setSessionTime] = useState({ time: 0, duration: 0 });
  const [pictureInPicture, setPictureInPicture] = useState(false);
  const [error, setError] = useState("");
  const gesture = useViewerGestures({
    tap: toggleFocus,
    close: () => dismiss(),
    previous: onPrevious,
    next: onNext,
    end: onEnd ? () => dismiss(onEnd) : undefined,
    navigationAllowed: !captionOpen && !drawerOpen && !sharing,
    scroll,
    // Past the first or the last post, or from left to right: the viewer follows the finger and
    // closes (owner, 3 Dec 2026). "Around you" stays: past the last post of the feed the list
    // still lands on what follows (`onEnd`).
    swipeToClose: !draft,
  });
  const canUsePiP = !!clip && typeof document !== "undefined" && document.pictureInPictureEnabled === true;

  function toggleFocus() {
    // A tap beside the open comments closes them; hiding them with the controls left a black
    // screen without a way out and a recording running (owner, 25 Dec 2026).
    if (drawerOpen) { closeDrawer(); return; }
    setFocused((hidden) => !hidden);
    gesture.stage.current?.focus({ preventScroll: true });
  }

  useLayoutEffect(() => {
    const stage = gesture.stage.current;
    queueMicrotask(() => stage?.focus({ preventScroll: true }));
  }, []);

  // Measured before paint, so the expand button never appears and disappears while swiping.
  useLayoutEffect(() => {
    const element = preview.current;
    if (!element) { setTruncated(false); return; }
    const measure = () => setTruncated(element.scrollHeight > element.clientHeight + 1);
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    return () => observer.disconnect();
  }, [caption]);

  function drawerFrames(): Keyframe[] {
    if (reducedMotion()) return [{ opacity: 0 }, { opacity: 1 }];
    const side = matchMedia("(min-width: 900px)").matches;
    return [{ transform: side ? "translateX(100%)" : "translateY(100%)" }, { transform: "none" }];
  }
  function toggleDrawer(next: NonNullable<typeof panel>) {
    if (panel === next) { closeDrawer(); return; }
    drawer.current?.getAnimations().forEach((animation) => animation.cancel());
    setCaptionOpen(false);
    setPanel(next);
    setDrawerShown(next);
  }
  function closeDrawer() {
    setPanel(null);
    const element = drawer.current;
    if (!element) { setDrawerShown(null); return; }
    const animation = element.animate([...drawerFrames()].reverse(),
      { duration: reducedMotion() ? fadeDuration : smallDuration, easing: easeInOut, fill: "forwards" });
    animation.finished.then(() => setDrawerShown(null), () => {});
  }
  useLayoutEffect(() => {
    if (!drawerOpen || !drawer.current) return;
    drawer.current.animate(drawerFrames(), { duration: reducedMotion() ? fadeDuration : smallDuration, easing: easeInOut });
  }, [drawerOpen]);

  useEffect(() => {
    const element = video.current;
    if (!element) return;
    let active = true;
    const syncPiP = () => setPictureInPicture(document.pictureInPictureElement === element);
    element.addEventListener("enterpictureinpicture", syncPiP);
    element.addEventListener("leavepictureinpicture", syncPiP);
    // Opening a video with its sound on is a tap: it pauses a voice message playing in the
    // background (it stays in the mini-player). Muted, both go on (Marco, 15 Dec 2026).
    if (!element.muted) { pauseHeld(); pauseChatSpeech(); }
    void (async () => {
      try {
        await element.play();
      } catch (failure) {
        if (!active || (failure instanceof DOMException && failure.name === "AbortError")) return;
        if (!element.muted && failure instanceof DOMException && failure.name === "NotAllowedError") {
          // Browsers can require muted autoplay. Keep the saved preference until the next explicit toggle.
          element.muted = true;
          setMuted(true);
          try { await element.play(); return; } catch { /* The play button stays available. */ }
        }
        if (active) setError(t("posts.videoTapPlay"));
      }
    })();
    return () => {
      active = false;
      element.pause();
      if (document.pictureInPictureElement === element) void document.exitPictureInPicture().catch(() => {});
      element.removeEventListener("enterpictureinpicture", syncPiP);
      element.removeEventListener("leavepictureinpicture", syncPiP);
    };
  }, [clip]);

  function syncPlayback(element: HTMLVideoElement) {
    setSessionTime({
      time: element.currentTime,
      duration: Number.isFinite(element.duration) ? element.duration : 0,
    });
  }

  async function togglePlayback() {
    const element = video.current;
    if (!element) return;
    if (!element.paused) { element.pause(); return; }
    if (!element.muted) { pauseHeld(); pauseChatSpeech(); }
    try {
      await element.play();
      setError("");
    } catch {
      setError(t("posts.videoErrorRetry"));
    }
  }

  function toggleMute() {
    const element = video.current;
    if (!element) return;
    element.muted = !element.muted;
    setMuted(element.muted);
    if (!element.muted && !element.paused) { pauseHeld(); pauseChatSpeech(); }
    try { localStorage.setItem(volumePreference, String(element.muted)); } catch { /* Session volume still applies. */ }
  }

  function seek(time: number) {
    const element = video.current;
    if (!element || !sessionTime.duration) return;
    element.currentTime = Math.min(sessionTime.duration, Math.max(0, time));
    syncPlayback(element);
  }

  async function togglePiP() {
    const element = video.current;
    if (!element) return;
    try {
      if (document.pictureInPictureElement === element) await document.exitPictureInPicture();
      else await element.requestPictureInPicture();
      setError("");
    } catch {
      setError(t("posts.pipUnavailable"));
    }
  }

  function onKeyDown(event: KeyboardEvent<HTMLDivElement>) {
    const target = event.target as HTMLElement;
    if (event.defaultPrevented || event.altKey || event.ctrlKey || event.metaKey) return;
    const editing = target.closest("input, textarea, select, [contenteditable=true], .viewer-full-caption");
    if (editing) return;
    if (event.key === "Enter" && target === gesture.stage.current) {
      event.preventDefault();
      toggleFocus();
    } else if (event.key === "ArrowUp" || event.key === "ArrowDown") {
      if (gesture.navigate(event.key === "ArrowUp" ? -1 : 1)) event.preventDefault();
    } else if ((event.key === "ArrowLeft" || event.key === "ArrowRight") && !captionOpen && !drawerOpen) {
      const delta = event.key === "ArrowLeft" ? -1 : 1;
      // Left and Right only seek videos; moving between items is Up and Down only.
      if (clip) {
        seek((video.current?.currentTime ?? 0) + delta * seekSeconds);
        event.preventDefault();
      }
    } else if (clip && event.key === " " && !target.closest("button, a")) {
      event.preventDefault();
      void togglePlayback();
    } else if (clip && event.key.toLowerCase() === "m") {
      event.preventDefault();
      toggleMute();
    }
  }

  // The card's Like animation (like-motion.ts) plus heart waves rippling outward (owner, 3 Dec 2026).
  const likeHeart = useRef<SVGSVGElement & HTMLSpanElement>(null);
  const likeBurst = useRef<HTMLSpanElement>(null);
  const likeCount = useRef<HTMLElement>(null);
  const likeWaves = useRef<(SVGSVGElement | null)[]>([]);
  const [liking, setLiking] = useState(false);
  const guest = useGuestAccount();
  async function like() {
    if (guestPublic || guest || liking) return;
    if (!post.liked && post.audience === "public" && refusedInLockdown("like", () => void like())) return;
    const remote = dummy || post.dummy ? undefined : backend().posts.like;
    setLiking(true);
    try {
      if (remote) await remote(post);
      else {
        post.liked = !post.liked;
        post.likes += post.liked ? 1 : -1;
        saveDemo();
      }
      animateLike({ heart: likeHeart.current, burst: likeBurst.current, count: likeCount.current, waves: likeWaves.current }, post.liked);
    } catch (error) {
      notify(error instanceof Error ? error.message : t("posts.likeError"));
    } finally {
      setLiking(false);
    }
  }

  const canReport = !dummy && !own && !!backend().posts.report && !guestPublic;

  let media: ReactNode;
  const posterSrc = attachment ? attachment.poster || attachment.feed || attachment.thumbnail : post.image ? pictureSrc(`post/${post.id}`, post.image, shape) : undefined;
  // The picture's colour flows into the background around it (PostMediaViewer.css).
  const tint = usePictureTint(REFINED ? posterSrc ?? attachment?.thumbnail ?? (post.video ? videoPlaceholder(`post/${post.id}`, shape) : undefined) : undefined);
  if (clip) {
    media = (<>
      {posterSrc && !videoReady ? <img className="viewer-poster" src={posterSrc} alt="" aria-hidden="true" draggable={false} /> : null}
      <video
        ref={video}
        src={clip}
        poster={posterSrc}
        playsInline
        muted={muted}
        preload="auto"
        onLoadedMetadata={({ currentTarget }) => {
          syncPlayback(currentTarget);
          gesture.setMediaSize(currentTarget.videoWidth, currentTarget.videoHeight);
        }}
        onLoadedData={() => setVideoReady(true)}
        data-ready={videoReady || undefined}
        onDurationChange={({ currentTarget }) => syncPlayback(currentTarget)}
        onTimeUpdate={({ currentTarget }) => syncPlayback(currentTarget)}
        onPlay={() => { setPlaying(true); setError(""); }}
        onPause={() => setPlaying(false)}
        onEnded={() => setPlaying(false)}
        onError={() => setError(t("posts.videoError"))}
        aria-label={post.imageAlt || t("posts.altPostVideo")}
        data-component="PostMediaViewer"
      />
    </>);
  } else {
    media = attachment || post.image || post.video ? (
      <img
        src={attachment ? (attachment.kind === "image" && attachment.source) || attachment.feed || attachment.thumbnail : (post.video
          ? videoPlaceholder(`post/${post.id}`, shape)
          : post.image ? pictureSrc(`post/${post.id}`, post.image, shape) : undefined)}
        alt={post.imageAlt || t(post.video || attachment?.kind === "video" ? "posts.altPostVideo" : "posts.altPhoto")}
        data-media-placeholder={post.video ? "video" : undefined}
        style={attachment ? { backgroundImage: `url("${attachment.feed || attachment.thumbnail}")`, backgroundSize: "contain", backgroundRepeat: "no-repeat", backgroundPosition: "center" } : undefined}
        data-component="PostMediaViewer"
        draggable={false}
        onLoad={({ currentTarget }) => gesture.setMediaSize(currentTarget.naturalWidth, currentTarget.naturalHeight)}
      />
    ) : null;
  }

  return (
    <div className="viewer-item" style={tint ? { "--viewer-tint": tint } as CSSProperties : undefined} data-post-id={post.id} data-focus-mode={focused || undefined} data-entering={entering || undefined} data-comments={(REFINED && drawerOpen) || undefined} onKeyDown={onKeyDown}>
      <div
        ref={gesture.stage}
        {...gesture.stageHandlers}
        className="stage"
        data-component="PostMediaViewer"
        role="group"
        aria-label={t("posts.a11yMediaSurface")}
        tabIndex={-1}
      >
        <div ref={gesture.reel} className="viewer-reel">
          <div className="viewer-media">{media}</div>
          {neighbors.previous && <img className="viewer-neighbor previous" src={neighbors.previous} alt="" aria-hidden="true" draggable={false} />}
          {neighbors.next && <img className="viewer-neighbor next" src={neighbors.next} alt="" aria-hidden="true" draggable={false} />}
        </div>
      </div>
      {details && <PostDetails post={post} own={own} onClose={() => setDetails(false)} />}
      <div className="viewer-chrome" data-hidden={focused || undefined} inert={focused} aria-hidden={focused}>
        <button className="viewer-close" type="button" aria-label={t("posts.a11yCloseFullscreen")} onClick={(event) => dismiss(undefined, event.detail > 0)}>
          {REFINED ? <Lucide name="x" size={24} /> : "×"}
        </button>
        {!draft && (REFINED || canReport) && <button className="viewer-options" type="button" aria-label={t("posts.a11yPostOptions")} aria-haspopup="menu" aria-expanded={!!options}
          onClick={({ currentTarget }) => {
            const { right, bottom } = currentTarget.getBoundingClientRect();
            setOptions({ x: right, y: bottom + 6, opener: currentTarget });
          }}>{REFINED ? <Lucide name="ellipsis" size={24} /> : "⋯"}</button>}
        {!draft && mediaIsAi(post, position) && <AiLabel className="viewer-ai ai-badge" />}
        {onPrevious && <button className="viewer-previous" type="button" aria-label={t("posts.a11yPreviousMedia")} onClick={() => gesture.navigate(-1)}><Chevron up /></button>}
        {(onNext || onEnd) && <button className="viewer-next" type="button" aria-label={t("posts.a11yNextMedia")} onClick={() => gesture.navigate(1)}><Chevron /></button>}
        {draft ? null : <aside className="media-actions" data-component="PostMediaViewer">
          <button type="button" className="viewer-like" aria-label={t(post.liked ? "posts.a11yUnlike" : "posts.a11yLike")} aria-pressed={post.liked} disabled={!!guestPublic || !!guest || liking} onClick={like}>
            <span className="viewer-heart-wrap" aria-hidden="true">
              <span ref={likeBurst} className="viewer-like-burst" />
              {[0, 1].map((wave) => <svg key={wave} ref={(node) => { likeWaves.current[wave] = node; }} className="viewer-like-wave" width="24" height="22" viewBox="0 0 24 22">
                <path d={HEART_PATH} />
              </svg>)}
              {REFINED ? <span ref={likeHeart} className="viewer-heart-icon"><Lucide name="heart" size={23} filled={post.liked} /></span>
                : <svg ref={likeHeart} className="viewer-heart" width="24" height="22" viewBox="0 0 24 22"><path d={HEART_PATH} /></svg>}
            </span>
            <small ref={likeCount}>{post.likes}</small>
          </button>
          <button type="button" aria-label={t("posts.a11yShowComments")} aria-expanded={panel === "comments"} onClick={() => toggleDrawer("comments")}>
            {REFINED ? <Lucide name="message-circle" size={23} /> : <Icon name="comment" />}<small>{post.comments.length}</small>
          </button>
          {!dummy && (!post.status || post.status === "published") && <button type="button" aria-label={t("posts.share")} aria-haspopup="dialog" aria-expanded={sharing} onClick={() => { setCaptionOpen(false); setSharing(true); }}>
            {REFINED ? <Lucide name="share-2" size={23} /> : <Icon name="share" />}
          </button>}
        </aside>}
        {captionOpen && <button className="viewer-caption-shade" type="button" aria-label={t("posts.a11yDismissCaption")} tabIndex={-1} onClick={() => setCaptionOpen(false)} />}
        <div className="viewer-bottom">
          {clip && !draft ? <PostAudioCaption key={clip} clip={clip} player={video} time={sessionTime.time} playing={playing} hidden={captionOpen} /> : null}
          {clip && (
            <div className="viewer-playback" inert={captionOpen} aria-hidden={captionOpen}>
              {error && <p role="status" className="play-error">{error}</p>}
              <button type="button" aria-label={t(playing ? "posts.a11yPauseVideo" : "posts.a11yPlayVideo")} onClick={togglePlayback}>
                <span aria-hidden="true">{playing ? "Ⅱ" : "▶"}</span>
              </button>
              <span className="viewer-time" aria-hidden="true">{videoTime(sessionTime.time)}</span>
              <input
                aria-label={t("posts.a11yVideoProgress")}
                aria-valuetext={t("posts.videoTimeOf", { time: videoTime(sessionTime.time), duration: videoTime(sessionTime.duration) })}
                type="range"
                min={0}
                max={sessionTime.duration || 1}
                step={0.01}
                value={sessionTime.time}
                disabled={!sessionTime.duration}
                onChange={(event) => seek(event.currentTarget.valueAsNumber)}
              />
              <span className="viewer-time" aria-hidden="true">{videoTime(sessionTime.duration)}</span>
              <button className="sound" type="button" aria-label={t(muted ? "posts.a11yUnmuteVideo" : "posts.a11yMuteVideo")} aria-pressed={!muted} onClick={toggleMute}>
                {t(muted ? "posts.soundOff" : "posts.soundOn")}
              </button>
              {canUsePiP && (
                <button type="button" aria-label={t(pictureInPicture ? "posts.a11yExitPip" : "posts.a11yPip")} onClick={togglePiP} disabled={!sessionTime.duration}>
                  <span className="viewer-pip-icon" aria-hidden="true" />
                </button>
              )}
            </div>
          )}
          {draft ? <footer className="viewer-draft" data-component="PostMediaViewer">
            {draft.busy?.includes(position) && <p className="viewer-draft-status" role="status">{t("posts.applyingEdits")}</p>}
            {draft.onEdit && attachment?.kind === "image" && <button className="viewer-post-link viewer-edit" type="button"
              disabled={draft.busy?.includes(position)} onClick={() => draft.onEdit?.(position)}>
              <svg width="16" height="16" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round"><path d="M4 20h4L19 9l-4-4L4 16v4Z" /><path d="m13.5 6.5 4 4" /></svg> {t("posts.edit")}
            </button>}
          </footer> : <footer data-component="PostMediaViewer">
            {audio ? <PostAudioPlayer key={post.id} clip={audio} onPlaying={setClipPlaying} /> : null}
            {caption && REFINED ? (
              // The whole text, always (Marco, 24 Dec 2026); only one taller than the picture leaves room for scrolls.
              <div className="viewer-text" tabIndex={0} role="group" aria-label={t("posts.a11yFullCaption")}><Highlight text={caption} query={query} /></div>
            ) : caption && (
              <div className="viewer-caption" data-truncated={truncated || undefined}>
                <p ref={preview} className="viewer-caption-preview" aria-hidden={captionOpen}><Highlight text={caption} query={query} /></p>
                <section
                  className="viewer-full-caption"
                  aria-label={t("posts.a11yFullCaption")}
                  id={captionId}
                  data-expanded={captionOpen || undefined}
                  inert={!captionOpen}
                  tabIndex={0}
                >
                  <p><Highlight text={caption} query={query} /></p>
                </section>
                {(truncated || captionOpen) && !drawerOpen && !drawerShown ? <button
                  className="viewer-caption-toggle"
                  type="button"
                  aria-label={t(captionOpen ? "posts.a11yCollapseCaption" : "posts.a11yExpandCaption")}
                  aria-controls={captionId}
                  aria-expanded={captionOpen}
                  onClick={() => setCaptionOpen(!captionOpen)}
                >
                  <span className="viewer-chevron" aria-hidden="true" />
                </button> : null}
              </div>
            )}
            {attachment?.document ? (
              <div className="viewer-document">
                <span><strong>{attachment.document.filename}</strong><small>{formatBytes(attachment.document.size)}{attachment.document.pages
                  ? " · " + t("chats.pageCount", { count: attachment.document.pages }) : ""}</small></span>
                <button type="button" className="viewer-post-link" onClick={async () => {
                  const document = attachment.document;
                  if (!document) return;
                  try { savePostFile(await document.download(), document.filename); }
                  catch { notify(t("posts.downloadDocumentRetry")); }
                }}>{t("posts.downloadDocument")}</button>
              </div>
            ) : null}
            {REFINED ? <div className="viewer-author-row">
              <button className="author" type="button" onClick={() => dismiss(() => onAuthor(author.id))}>
                <img src={avatarSrc(author)} alt="" width={48} height={48} className="avatar" />
                <strong><Highlight text={postAuthorName(author, post, false, own)} query={query} /></strong>
              </button>
              <div className="viewer-meta">
                <button type="button" aria-label={t("posts.details")} onClick={() => setDetails(true)}>
                  <AudienceIcon kind={post.audience} size={14} external={hasExternalPosts(post, own)} />
                </button>
                <span>{[created === undefined ? post.time : formatPostTime(created, now), post.location ? locationText(post.location) : ""].filter(Boolean).join(" · ")}</span>
              </div>
              {onViewPost && <button className="viewer-post-link" type="button" onClick={() => dismiss(onViewPost)}>{t("posts.viewPost")}</button>}
            </div> : <div className="viewer-author-row">
              <button className="author" type="button" onClick={() => dismiss(() => onAuthor(author.id))}>
                <img src={avatarSrc(author)} alt="" width={44} height={44} className="avatar" />
                <span>
                  <strong><Highlight text={postAuthorName(author, post, false, post.authorId === demo.me.id)} query={query} /></strong>
                  <small>{created === undefined ? post.time : formatPostTime(created, now)}</small>
                </span>
              </button>
              <button type="button" className="viewer-post-link" aria-label={t("posts.details")} onClick={() => setDetails(true)}>
                <AudienceIcon kind={post.audience} size={18} external={hasExternalPosts(post, own)} />
              </button>
              {onViewPost && <button className="viewer-post-link" type="button" onClick={() => dismiss(onViewPost)}>{t("posts.viewPost")}</button>}
            </div>}
          </footer>}
        </div>
        {options && <ActionsMenu label={t("posts.a11yPostOptions")} anchor={options} opener={options.opener} onClose={() => setOptions(undefined)}
          actions={[
            ...(REFINED ? [{ id: "details", icon: "audience" as const, label: t("posts.details"), run: () => setDetails(true) }] : []),
            ...(canReport ? [{ id: "report", icon: "report" as const, label: t("posts.reportPost"), danger: true, run: () => setReport(true) }] : []),
          ]} />}
        {report && <PostReport post={post} authorName={postAuthorName(author, post, false, own)}
          onClose={(gone) => { setReport(false); if (gone) dismiss(); }} />}
        {sharing && <PostShare post={post} own={own} publicVisitor={guestPublic} onClose={() => setSharing(false)} />}
        {drawerShown && !draft && (
          <section ref={drawer} className="comment-drawer" data-component="PostMediaViewer" data-panel={drawerShown} data-closing={!drawerOpen || undefined} inert={!drawerOpen}>
            {REFINED ? null : <button className="drawer-close" type="button" aria-label={t("posts.a11yCloseComments")} onClick={closeDrawer}>×</button>}
            <PostComments post={post} guestPublic={guestPublic} dummy={dummy} onClose={closeDrawer} />
          </section>
        )}
      </div>
    </div>
  );
}

/** A plain chevron: the viewer's up and down arrows are hints, not buttons. */
function Chevron({ up = false }: { up?: boolean }) {
  if (REFINED) return <Lucide name={up ? "chevron-up" : "chevron-down"} size={22} />;
  return (
    <svg width="22" height="22" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round">
      <path d={up ? "m6 15 6-6 6 6" : "m6 9 6 6 6-6"} />
    </svg>
  );
}

/** Captions generated from the audio already available to this viewer. */
function PostAudioCaption({ clip, player, time, playing, hidden }: {
  clip: string; player: RefObject<HTMLVideoElement | null>; time: number; playing: boolean; hidden: boolean;
}) {
  const [words, setWords] = useState<TranscriptWord[]>([]);
  const [status, setStatus] = useState<"idle" | "loading" | "missing" | "failed">("idle");
  const [shown, setShown] = useState(false);
  const [playingTime, setPlayingTime] = useState(0);

  useEffect(() => {
    if (!shown || !playing || hidden) return;
    let frame = 0;
    const update = () => {
      if (player.current) setPlayingTime(player.current.currentTime);
      frame = requestAnimationFrame(update);
    };
    update();
    return () => cancelAnimationFrame(frame);
  }, [shown, playing, hidden, player]);

  async function toggle() {
    if (words.length) { setShown(!shown); return; }
    setStatus("loading");
    try {
      const [{ roughTranscript }, response] = await Promise.all([import("#lib/whistle/engine"), fetch(clip)]);
      if (!response.ok) throw new Error("Audio unavailable");
      const transcript = await roughTranscript(await response.blob());
      setWords(transcript.words ?? []);
      setStatus(transcript.words?.length ? "idle" : "missing");
      setShown(!!transcript.words?.length);
    } catch {
      setStatus("failed");
    }
  }

  const currentTime = playing ? playingTime : time;
  const index = words.findIndex((word) => word.end > currentTime);
  const lineStart = Math.floor(index / 6) * 6;
  return <div className="viewer-audio-captions" hidden={hidden}>
    {shown && index >= 0 ? <p aria-label={t("posts.spokenWords")}>
      {words.slice(lineStart, lineStart + 6).map((word, i) => <span key={lineStart + i}>
        {i === 0 ? "" : " "}
        {playing && lineStart + i === index && word.start <= currentTime ? <mark>{word.word}</mark> : word.word}
      </span>)}
    </p> : null}
    <button type="button" className="viewer-post-link" disabled={status === "loading"}
      aria-pressed={shown} onClick={() => void toggle()}>
      {status === "loading" ? t("posts.transcribingAudio") : shown ? t("posts.hideSubtitles") : t("posts.showSubtitles")}
    </button>
    {status === "missing" || status === "failed" ? <span role="status">
      {status === "missing" ? t("posts.noSpeech") : t("posts.transcriptionFailed")}
    </span> : null}
  </div>;
}
