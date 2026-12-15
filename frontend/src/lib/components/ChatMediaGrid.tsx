import { useChatMediaVisibility } from "./use-chat-media-visibility";
import MediaThumbnail from "./MediaThumbnail";
/**
 * Photos and videos in a chat bubble (docs/specs/chat-media.md). Each tile has its final shape
 * from the start (one item: its own aspect ratio; several: a grid of squares, "+N" on the last
 * of four), shows the blurred preview from the message until the decrypted thumb arrives, a play
 * icon and the duration on videos, and the sender's upload progress or "Not sent · Retry".
 * Media sync (docs/specs/media-sync.md): an item that waits for a tap (unknown senders, the
 * auto-download settings) stays blurred with "Tap to download"; one whose server copy is gone
 * says "Requested · waiting for your other device" or "Not available on this device · Open on
 * your phone"; web-only accounts see "Available for N more days · Get the app to keep it".
 * Timed media that ran out says "Media expired".
 * Apple: `ChatMediaGridView` in `ChatMediaViews.swift`.
 */
import { useEffect, useRef, useState } from "react";
import { useStore } from "#lib/store";
import { chatMediaUrl, isVisual, mediaClock, retryChatMedia } from "#lib/chat-media";
import { formatBytes } from "#lib/chat-files";
import { allowMedia, availabilityLine, daysLeft, showsAvailability } from "#lib/media-sync";
import type { Conversation, Message } from "#lib/types";
import { t, tRich, useLanguage } from "#lib/i18n";
import { ChatPhotoProtectionNotice, communityMediaProtected, useChatPhotoProtection } from "./ChatPhotoProtection";
import "./ChatMediaGrid.css";

interface Props {
  chat: Conversation;
  message: Message;
  /** Opens the full-screen viewer at this item. */
  onOpen: (index: number) => void;
  /** The sender's failed upload: try again. */
  onRetry?: () => void;
  /** Whether the account has a native app (default: what this browser learned at sign-in). */
  native?: boolean | null;
  playInline?: boolean;
}

const SHOWN = 4;

/** Play only permitted, non-expiring videos while their chat bubble is in view. */
function InlineVideo({ chat, message, index }: { chat: Conversation; message: Message; index: number }) {
  const box = useRef<HTMLSpanElement>(null);
  const video = useRef<HTMLVideoElement>(null);
  const [visible, setVisible] = useState(false);
  const [playing, setPlaying] = useState(false);
  const source = visible ? chatMediaUrl(chat, message, index, "full").url : undefined;

  useEffect(() => {
    const node = box.current;
    const reducedData = (navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData;
    if (!node || reducedData) return;
    let inView = false;
    const update = () => {
      const active = inView && document.visibilityState === "visible";
      setVisible(active);
      if (!active) setPlaying(false);
    };
    const observer = new IntersectionObserver(([entry]) => {
      inView = (entry?.intersectionRatio ?? 0) >= 0.5;
      update();
    }, { threshold: 0.5 });
    observer.observe(node);
    document.addEventListener("visibilitychange", update);
    return () => {
      observer.disconnect();
      document.removeEventListener("visibilitychange", update);
    };
  }, []);

  useEffect(() => {
    const player = video.current;
    if (!source || !player) return;
    void player.play().catch(() => undefined);
    return () => { player.pause(); };
  }, [source]);

  return (
    <span ref={box} className="cm-inline-video" aria-hidden="true">
      {source ? <video ref={video} src={source} muted loop playsInline
        onPlaying={() => setPlaying(true)} onPause={() => setPlaying(false)} onError={() => setPlaying(false)}
        className={playing ? "playing" : undefined} /> : null}
    </span>
  );
}

function Tile({ chat, message, index, position, total, onOpen, more, playInline }: { chat: Conversation; message: Message; index: number; position: number; total: number; onOpen: () => void; more: number; playInline: boolean }) {
  const item = message.media![index];
  const image = useRef<HTMLImageElement>(null);
  const [retina, setRetina] = useState(false);
  const thumb = chatMediaUrl(chat, message, index, "thumb");
  const full = item.kind === "image" ? chatMediaUrl(chat, message, index, "full", true) : undefined;
  const feed = retina && !full?.url ? chatMediaUrl(chat, message, index, "feed") : undefined;
  const sharp = full?.url ?? feed?.url ?? thumb.url;
  const community = communityMediaProtected(chat, message);
  const [tile, setTile] = useState<HTMLDivElement | null>(null);
  const protection = useChatPhotoProtection(chat.id, message, index, sharp, community, false, tile);
  useEffect(() => {
    const node = image.current;
    if (!node) return;
    const update = () => {
      const { width, height } = node.getBoundingClientRect();
      const scale = Math.max(width / item.width, height / item.height);
      setRetina(scale * Math.max(item.width, item.height) * devicePixelRatio > 480);
    };
    update();
    const observer = new ResizeObserver(update);
    observer.observe(node);
    window.addEventListener("resize", update);
    return () => { observer.disconnect(); window.removeEventListener("resize", update); };
  }, [thumb.url, item.width, item.height]);
  const [loaded, setLoaded] = useState(false);
  const at = { position: position + 1, total };
  const label = item.kind === "video"
    ? (item.duration ? t("chats.tileVideoDuration", { ...at, duration: mediaClock(item.duration) }) : t("chats.tileVideo", at))
    : t("chats.tilePhoto", at);
  const openLabel = item.kind === "video"
    ? (item.duration ? t("chats.tileOpenVideoDuration", { ...at, duration: mediaClock(item.duration) }) : t("chats.tileOpenVideo", at))
    : t("chats.tileOpenPhoto", at);
  if (thumb.state === "expired") {
    return (
      <div className="cm-tile expired" role="img" aria-label={t("chats.tileExpired", { label })} data-component="ChatMediaGrid">
        <span data-component="ChatMediaGrid">{t("chats.mediaExpired")}</span>
      </div>
    );
  }
  if (thumb.state === "tap" || thumb.state === "requested" || thumb.state === "unavailable") {
    // Only the blurred preview from the message: nothing was fetched.
    const video = item.kind === "video";
    const tapLabel = item.size
      ? t(video ? "chats.tapDownloadVideoSize" : "chats.tapDownloadPhotoSize", { ...at, size: formatBytes(item.size) })
      : t(video ? "chats.tapDownloadVideo" : "chats.tapDownloadPhoto", at);
    return (
      <div className="cm-tile waiting" data-state={thumb.state} style={item.blur && !protection.covered ? { backgroundImage: `url("${item.blur}")` } : undefined}
        role="group" aria-label={label} data-component="ChatMediaGrid">
        {thumb.state === "tap" ? (
          <button type="button" className="cm-download" onClick={() => allowMedia(chat, message, index)}
            aria-label={tapLabel} data-component="ChatMediaGrid">
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><path d="M12 4v11m0 0-4.5-4.5M12 15l4.5-4.5M5 19h14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
            <span data-component="ChatMediaGrid">{t("chats.tapToDownload")}</span>
            {item.size ? <small data-component="ChatMediaGrid">{formatBytes(item.size)}</small> : null}
          </button>
        ) : (
          <span className="cm-gone" role="status" data-component="ChatMediaGrid">
            {thumb.state === "requested" ? t("chats.mediaRequestedWaiting")
              : tRich("chats.notAvailableOpenPhone", { b: (chunks) => <strong data-component="ChatMediaGrid">{chunks}</strong> })}
          </span>
        )}
        {item.kind === "video" && item.duration ? <span className="cm-duration" aria-hidden="true" data-component="ChatMediaGrid">{mediaClock(item.duration)}</span> : null}
      </div>
    );
  }
  if (protection.status && sharp) {
    return <div ref={setTile} className="cm-tile chat-photo-covered" data-component="ChatMediaGrid" aria-label={label}>
      <img ref={image} src={sharp} alt="" draggable={false} data-component="ChatMediaGrid" />
      <ChatPhotoProtectionNotice status={protection.status} reveal={protection.reveal} />
    </div>;
  }
  return (
    // The same thumbnail as posts: tap opens the viewer, a pinch opens it with the zoom carrying on.
    <MediaThumbnail className="cm-tile" aria-label={openLabel} onOpen={onOpen}
      style={item.blur && !protection.covered ? { backgroundImage: `url("${item.blur}")` } : undefined} data-state={loaded ? "ready" : thumb.state}
      data-source={thumb.source} data-component="ChatMediaGrid">
      {sharp ? <img ref={image} src={sharp} alt="" draggable={false} onLoad={() => setLoaded(true)} data-component="ChatMediaGrid" /> : null}
      {thumb.state === "failed" ? (
        <span className="cm-failed" data-component="ChatMediaGrid">{t("chats.couldntLoad")}</span>
      ) : null}
      {item.kind === "video" ? (
        <>
          {playInline && !community && !message.expiry && !message.upload && thumb.state !== "failed" ? <InlineVideo chat={chat} message={message} index={index} /> : null}
          <span className="cm-play" aria-hidden="true" data-component="ChatMediaGrid">
            <svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor"><path d="M8 5.5v13l11-6.5z" /></svg>
          </span>
          {item.duration ? <span className="cm-duration" aria-hidden="true" data-component="ChatMediaGrid">{mediaClock(item.duration)}</span> : null}
        </>
      ) : null}
      {more > 0 ? <span className="cm-more" aria-hidden="true" data-component="ChatMediaGrid">+{more}</span> : null}
    </MediaThumbnail>
  );
}

export default function ChatMediaGrid({ chat, message, onOpen, onRetry, native, playInline = true }: Props) {
  useStore();
  useLanguage();
  // Photos and videos only (voice messages and files: ChatFiles), with their index in the message.
  const { ref, ready } = useChatMediaVisibility();
  const visual = (message.media ?? []).map((item, index) => ({ item, index })).filter(({ item }) => isVisual(item));
  const media = visual.map(({ item }) => item);
  if (!media.length) return null;
  const single = media.length === 1;
  const shown = visual.slice(0, SHOWN);
  const ratio = single ? Math.min(2, Math.max(0.5, media[0].width / media[0].height)) : 1;
  const upload = message.upload;
  const expired = ready && shown.some(({ index }) => chatMediaUrl(chat, message, index, "thumb").state === "expired");
  const failed = ready && shown.some(({ index }) => chatMediaUrl(chat, message, index, "thumb").state === "failed");
  // The server copy is gone: the tile says so, the "Available for N more days" line would not fit.
  const gone = ready && shown.some(({ index }) => ["requested", "unavailable"].includes(chatMediaUrl(chat, message, index, "thumb").state));
  return (
    <div ref={ref} className="cm" data-component="ChatMediaGrid">
      <div className={["cm-grid", single ? "single" : "multi"].join(" ")} data-count={Math.min(media.length, SHOWN)}
        style={single ? { aspectRatio: `${ratio}` } : undefined} data-component="ChatMediaGrid">
        {shown.map(({ index }, position) => ready ? (
          <Tile key={index} chat={chat} message={message} index={index} position={position} total={media.length} onOpen={() => onOpen(index)}
            more={position === SHOWN - 1 ? media.length - SHOWN : 0} playInline={playInline} />
        ) : <div key={index} className="cm-tile" data-component="ChatMediaGrid" />)}
        {upload ? (
          <div className="cm-upload" role="status" data-phase={upload.phase} data-component="ChatMediaGrid">
            {upload.phase === "failed" ? (
              <button type="button" onClick={onRetry} data-component="ChatMediaGrid">{t("chats.notSentRetry")}</button>
            ) : (
              <span data-component="ChatMediaGrid">
                {upload.phase === "preparing" ? t("chats.preparing") : upload.phase === "sending" ? t("chats.sending")
                  : t("chats.uploading", { percent: upload.total ? Math.round((100 * upload.done) / upload.total) : 0 })}
              </span>
            )}
            {upload.phase === "uploading" ? (
              <progress max={upload.total || 1} value={upload.done} aria-label={t("chats.a11yUploadProgress")} data-component="ChatMediaGrid" />
            ) : null}
          </div>
        ) : null}
      </div>
      {expired ? null : failed ? (
        <button type="button" className="cm-retry" onClick={() => visual.forEach(({ index }) => retryChatMedia(chat, message, index))} data-component="ChatMediaGrid">
          {t("chats.couldntLoadRetry")}
        </button>
      ) : null}
      {!expired && !gone && showsAvailability(message, native) ? (
        <small className="cm-note cm-available" data-component="ChatMediaGrid">{availabilityLine(daysLeft(message.sentAt) ?? 0)}</small>
      ) : null}
    </div>
  );
}
