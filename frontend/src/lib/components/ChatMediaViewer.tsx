import { messageTime } from "#lib/message-presentation";
/**
 * Full-screen photos and videos of a chat (docs/specs/chat-media.md): the post viewer's surface,
 * gestures and controls (`PostMediaViewer.css`, `useViewerGestures`: pinch and double-tap zoom,
 * swipe up and down between every photo and video of this chat, yours and theirs, in chat order
 * from the tapped one; past either end or a swipe from left to right closes it, like the post
 * viewer; Escape closes too), videos autoplay muted and loop,
 * video playback, and Download (the decrypted file with a sensible name) plus Share where the
 * browser can share files (Save to Photos/Files on phones). It uses the post viewer's surface
 * styles (`data-component="PostMediaViewer"` on the dialog and stage). Apple: `ChatMediaViewer` in
 * `ChatMediaViews.swift` (share sheet with Save to Photos and Save to Files).
 */
import { useEffect, useLayoutEffect, useRef, useState, type KeyboardEvent } from "react";
import Modal from "#lib/Modal";
import { useStore } from "#lib/store";
import { easeInOut, fadeDuration, reducedMotion, smallDuration } from "#lib/motion";
import { personById, notify } from "#lib/demo";
import { allowMedia } from "#lib/media-sync";
import { canShareFiles, chatMediaList, chatMediaUrl, downloadChatMedia, mediaClock, shareChatMedia } from "#lib/chat-media";
import type { Conversation } from "#lib/types";
import { useViewerGestures } from "./viewer-gestures";
import "./PostMediaViewer.css";
import "./ChatMediaViewer.css";
import { isPdf, riskyFile } from "#lib/chat-files";
import { RiskyFileDialog } from "./ChatFiles";
import ChatPdfViewer from "./ChatPdfViewer";
import { MediaExpiryTile } from "./ChatMessageActions";
import { t, useLanguage } from "#lib/i18n";

import { ChatPhotoProtectionNotice, communityMediaProtected, isStrangerPhoto, useChatPhotoProtection, useStrangerPhotoSetting } from "./ChatPhotoProtection";

interface Props {
  chat: Conversation;
  messageId: string;
  index: number;
  onClose: () => void;
}

export default function ChatMediaViewer({ chat, messageId, index, onClose }: Props) {
  useStore();
  useLanguage();
  const protectStrangers = useStrangerPhotoSetting();
  const privateMessage = chat.messages.find(({ id }) => id === messageId)?.expiry;
  const all = chatMediaList(chat).filter(({ message }) =>
    privateMessage ? message.id === messageId && message.expiry?.status === "opened" : !message.expiry);

  const [position, setPosition] = useState(() => Math.max(0, all.findIndex((m) => m.message.id === messageId && m.index === index)));
  const surface = useRef<HTMLDivElement>(null);
  const closing = useRef(false);
  const scroll = useRef({ time: -Infinity, delta: 0, used: false }).current;
  const [chromeHidden, setChromeHidden] = useState(false);
  const current = all[Math.min(position, all.length - 1)];

  function dismiss() {
    if (closing.current) return;
    closing.current = true;
    const dialog = surface.current?.closest("dialog");
    if (!dialog) { onClose(); return; }
    const reduced = reducedMotion();
    const animation = dialog.animate(
      reduced ? [{ opacity: 1 }, { opacity: 0 }] : [{ opacity: 1, scale: 1 }, { opacity: 0, scale: 0.97 }],
      { duration: reduced ? fadeDuration : smallDuration, easing: easeInOut, fill: "forwards" },
    );
    animation.finished.then(onClose, onClose);
  }
  if (!current) return null;
  const neighbor = (offset: number) => {
    const entry = all[position + offset];
    if (entry && (communityMediaProtected(chat, entry.message) || (protectStrangers && isStrangerPhoto(entry.message, entry.index)))) return undefined;
    return entry ? chatMediaUrl(chat, entry.message, entry.index, "thumb").url : undefined;
  };
  return (
    <Modal aria-label={t("chats.a11yMediaViewer")} onClose={() => dismiss()} animateOpening={false} className="media-viewer chat-media-viewer" data-component="PostMediaViewer" data-viewer="chat">
      <div ref={surface} className="viewer-surface">
        <Item
          key={`${current.message.id}:${current.index}`}
          chat={chat}
          entry={current}
          position={position}
          count={all.length}
          neighbors={{ previous: neighbor(-1), next: neighbor(1) }}
          scroll={scroll}
          focused={chromeHidden}
          setFocused={setChromeHidden}
          dismiss={dismiss}
          onPrevious={position > 0 ? () => setPosition(position - 1) : undefined}
          onNext={position < all.length - 1 ? () => setPosition(position + 1) : undefined}
        />
      </div>
    </Modal>
  );
}

interface ItemProps {
  chat: Conversation;
  entry: ReturnType<typeof chatMediaList>[number];
  position: number;
  count: number;
  neighbors: { previous?: string; next?: string };
  scroll: { time: number; delta: number; used: boolean };
  focused: boolean;
  setFocused: (update: (hidden: boolean) => boolean) => void;
  dismiss: () => void;
  onPrevious?: () => void;
  onNext?: () => void;
}

function Item({ chat, entry, position, count, neighbors, scroll, focused, setFocused, dismiss, onPrevious, onNext }: ItemProps) {
  const { message, index } = entry;
  const item = message.media![index];
  const video = useRef<HTMLVideoElement>(null);
  const [playing, setPlaying] = useState(false);
  const [muted, setMuted] = useState(true);
  const [readyVideo, setReadyVideo] = useState<string>();
  const [time, setTime] = useState({ time: 0, duration: item.duration ?? 0 });
  const [busy, setBusy] = useState("");
  const [warning, setWarning] = useState<"download" | "share">();
  const pdf = item.kind === "file" && isPdf(item.filename, item.mime);
  const gesture = useViewerGestures({
    tap: () => {
      setFocused((hidden) => !hidden);
      gesture.stage.current?.focus({ preventScroll: true });
    },
    close: dismiss,
    previous: onPrevious,
    next: onNext,
    // Like the post viewer (owner, 5 Dec 2026): past the first or the last item, or a swipe from
    // left to right, pulls the viewer closed.
    end: dismiss,
    swipeToClose: true,
    navigationAllowed: true,
    scroll,
  });
  // Underneath: the feed size (or the video's poster); on top, the full file once decrypted.
  const feed = chatMediaUrl(chat, message, index, item.kind === "video" ? "poster" : "feed");
  const full = item.kind === "file" && !pdf ? { state: "ready", url: undefined } : chatMediaUrl(chat, message, index, "full");
  const thumb = chatMediaUrl(chat, message, index, "thumb");
  const community = communityMediaProtected(chat, message);
  const clip = item.kind === "video";
  const [photoStage, setPhotoStage] = useState<HTMLDivElement | null>(null);
  const protection = useChatPhotoProtection(chat.id, message, index,
    clip && community ? full.url : full.url ?? feed.url ?? thumb.url,
    community && (clip || item.kind === "image"), clip && community, photoStage);
  const [fileOpened, setFileOpened] = useState(false);
  const coveredFile = community && item.kind === "file" && !fileOpened;
  const sender = message.authorId === "me" ? t("chats.you") : personById(message.authorId).name;
  const expired = full.state === "expired" || (!pdf && thumb.state === "expired");
  // Media sync (docs/specs/media-sync.md): waiting for a tap, or gone from the server.
  const waiting = (pdf ? [full.state] : [thumb.state, full.state]).find((state) => state === "tap" || state === "requested" || state === "unavailable");

  useLayoutEffect(() => {
    const stage = gesture.stage.current;
    queueMicrotask(() => stage?.focus({ preventScroll: true }));
  }, []);
  useEffect(() => { gesture.setMediaSize(item.width, item.height); }, [item.width, item.height]);
  useEffect(() => {
    const element = video.current;
    if (!element || !full.url || community) return;
    void element.play().catch(() => undefined);
    return () => element.pause();
  }, [full.url, community]);

  async function save(action: "download" | "share") {
    setWarning(undefined);
    setBusy(action);
    try {
      if (action === "download") await downloadChatMedia(chat, message, index);
      else await shareChatMedia(chat, message, index);
    } catch (error) {
      const reason = (error as Error).message;
      if ((error as Error).name !== "AbortError") notify(/requested/.test(reason) ? t("chats.mediaRequested")
        : /unavailable/.test(reason) ? t("chats.mediaNotHere") : /^410\b|expired/.test(reason) ? t("chats.mediaHasExpired") : t("chats.tryAgainError"));
    } finally {
      setBusy("");
    }
  }
  function requestSave(action: "download" | "share") {
    if (item.kind === "file" && item.filename && riskyFile(item.filename)) setWarning(action);
    else void save(action);
  }
  function togglePlayback() {
    const element = video.current;
    if (!element) return;
    if (element.paused) void element.play(); else element.pause();
  }
  function onKeyDown(event: KeyboardEvent<HTMLDivElement>) {
    if (item.kind === "file") return;
    if (event.key === "ArrowUp" || event.key === "ArrowLeft") { if (gesture.navigate(-1)) event.preventDefault(); }
    else if (event.key === "ArrowDown" || event.key === "ArrowRight") { if (gesture.navigate(1)) event.preventDefault(); }
    else if (item.kind === "video" && event.key === " ") { event.preventDefault(); togglePlayback(); }
  }

  const backdrop = feed.url ?? thumb.url ?? item.blur;
  const videoReady = !!full.url && readyVideo === full.url;
  return (
    <div className="viewer-item" data-focus-mode={focused || undefined} onKeyDown={onKeyDown}>
      <div ref={gesture.stage} {...(item.kind === "file" ? {} : gesture.stageHandlers)} className="stage" data-document={item.kind === "file" || undefined} role="group" aria-label={t("chats.a11yMediaSurface")} tabIndex={-1} data-component="PostMediaViewer">
        <div ref={gesture.reel} className="viewer-reel">
          <div ref={setPhotoStage} className="viewer-media">
            {expired ? (
              <p className="cmv-expired" data-component="ChatMediaViewer">{item.kind === "video" ? t("chats.videoExpired") : item.kind === "file" ? t("chats.fileExpired") : t("chats.photoExpired")}</p>
            ) : waiting === "tap" ? (
              <button type="button" className="cmv-expired cmv-download" onClick={() => allowMedia(chat, message, index)} data-component="ChatMediaViewer">{t("chats.tapToDownload")}</button>
            ) : waiting === "requested" ? (
              <p className="cmv-expired" role="status" data-component="ChatMediaViewer">{t("chats.mediaRequestedWaiting")}</p>
            ) : waiting === "unavailable" ? (
              <p className="cmv-expired" role="status" data-component="ChatMediaViewer">{t("chats.mediaNotHere")}</p>
            ) : coveredFile ? (
              <div className="cmv-expired">
                <p>{t("groups.communityReviewUnchecked")}</p>
                <button type="button" className="button outline" onClick={() => setFileOpened(true)}>{t("groups.communityReviewContinue")}</button>
              </div>
            ) : item.kind === "file" && !pdf ? (
              <section className="cmv-pdf" aria-label={item.filename ?? t("chats.documentFallback")}>
                {thumb.url ? <div className="cmv-pdf-page"><img src={thumb.url} alt={t("chats.previewOf", { file: item.filename ?? t("chats.documentWord") })} /></div>
                  : <p role="status">{thumb.state === "failed" ? t("chats.previewUnavailableDownload") : t("chats.openingPreview")}</p>}
              </section>
            ) : pdf ? (
              full.url ? <ChatPdfViewer key={full.url} url={full.url} name={item.filename ?? "PDF"} />
                : <p className="cmv-expired" role="status" data-component="ChatMediaViewer">{full.state === "failed" ? t("chats.pdfLoadError") : t("chats.openingPdf")}</p>
            ) : item.kind === "video" && protection.covered ? (
              <p className="cmv-expired">{!full.url ? t("chats.opening") : null}</p>
            ) : item.kind === "video" ? (
              <>
              {backdrop && !videoReady && <img className="viewer-poster" src={backdrop} alt="" draggable={false} />}
              <video
                ref={video}
                src={full.url}
                poster={backdrop}
                playsInline
                muted={muted}
                loop
                controls={false}
                disablePictureInPicture={!!message.expiry}
                onContextMenu={message.expiry ? (event) => event.preventDefault() : undefined}
                aria-label={t("chats.a11yChatVideo")}
                onPlay={() => setPlaying(true)}
                onPause={() => setPlaying(false)}
                onTimeUpdate={({ currentTarget }) => setTime({ time: currentTarget.currentTime, duration: currentTarget.duration || item.duration || 0 })}
                onLoadedMetadata={({ currentTarget }) => gesture.setMediaSize(currentTarget.videoWidth, currentTarget.videoHeight)}
                onLoadedData={({ currentTarget }) => setReadyVideo(currentTarget.getAttribute("src") ?? undefined)}
                data-ready={videoReady || undefined}
                data-component="ChatMediaViewer"
              />
              </>
            ) : (
              <img
                className={protection.covered ? "chat-photo-blurred" : undefined}
                src={full.url ?? (protection.covered ? feed.url ?? thumb.url : backdrop)}
                alt={item.filename ? t("chats.photoNamed", { file: item.filename }) : t("chats.photo")}
                style={backdrop && !protection.covered ? { backgroundImage: `url("${backdrop}")`, backgroundSize: "contain", backgroundRepeat: "no-repeat", backgroundPosition: "center" } : undefined}
                draggable={false}
                onContextMenu={message.expiry ? (event) => event.preventDefault() : undefined}
                onLoad={({ currentTarget }) => gesture.setMediaSize(currentTarget.naturalWidth, currentTarget.naturalHeight)}
                data-component="ChatMediaViewer"
              />
            )}
          </div>
          {protection.status && !expired && !waiting ? <ChatPhotoProtectionNotice status={protection.status} reveal={protection.reveal} /> : null}
          {neighbors.previous && <img className="viewer-neighbor previous" src={neighbors.previous} alt="" aria-hidden="true" draggable={false} />}
          {neighbors.next && <img className="viewer-neighbor next" src={neighbors.next} alt="" aria-hidden="true" draggable={false} />}
        </div>
      </div>
      <div className="viewer-chrome" data-hidden={focused || undefined} inert={focused} aria-hidden={focused}>
        <button className="viewer-close" type="button" aria-label={t("chats.a11yCloseViewer")} onClick={dismiss}>×</button>
        {item.kind !== "file" && onPrevious && <button className="viewer-previous" type="button" aria-label={t("chats.a11yPreviousMedia")} onClick={() => gesture.navigate(-1)}><Chevron up /></button>}
        {item.kind !== "file" && onNext && <button className="viewer-next" type="button" aria-label={t("chats.a11yNextMedia")} onClick={() => gesture.navigate(1)}><Chevron /></button>}
        <div className="viewer-bottom">
          {item.kind === "video" && !expired && !protection.covered ? (
            <div className="viewer-playback">
              <button type="button" aria-label={playing ? t("chats.a11yPauseVideo") : t("chats.a11yPlayVideo")} onClick={togglePlayback}>
                <span aria-hidden="true">{playing ? "Ⅱ" : "▶"}</span>
              </button>
              <span className="viewer-time" aria-hidden="true">{mediaClock(time.time)}</span>
              <input aria-label={t("chats.a11yVideoProgress")} type="range" min={0} max={time.duration || 1} step={0.01} value={time.time}
                disabled={!time.duration} onChange={(event) => { if (video.current) video.current.currentTime = event.currentTarget.valueAsNumber; }} />
              <span className="viewer-time" aria-hidden="true">{mediaClock(time.duration)}</span>
              <button className="sound" type="button" aria-label={muted ? t("chats.a11yUnmuteVideo") : t("chats.a11yMuteVideo")}
                onClick={() => { if (video.current) video.current.muted = !muted; setMuted(!muted); }}>
                {muted ? t("chats.soundOff") : t("chats.soundOn")}
              </button>
            </div>
          ) : null}
          <footer className="cmv-footer" data-component="ChatMediaViewer">
            <div className="cmv-meta">
              <strong>{item.kind === "file" ? item.filename ?? t("chats.documentFallback") : sender}</strong>
              {/* i18n-ignore: a name and a separator */}
              <small>{item.kind === "file" ? `${sender} · ` : ""}{messageTime(message)}{count > 1 ? ` · ${t("chats.positionOf", { position: position + 1, count })}` : ""}</small>
              {message.text ? <p>{message.text}</p> : null}
              {message.expiry?.policy.kind === "timed" && <MediaExpiryTile message={message} onExpire={dismiss} />}
              {message.expiry?.policy.kind === "once" && <small>{t("chats.browserScreenshots")}</small>}
            </div>
            {!expired && !message.expiry && !protection.covered && !coveredFile ? (
              <div className="cmv-actions">
                <button type="button" className="button" onClick={() => requestSave("download")} disabled={!!busy || !!message.upload}>
                  {busy === "download" ? t("chats.saving") : t("chats.downloadButton")}
                </button>
                {canShareFiles() ? (
                  <button type="button" className="button" onClick={() => requestSave("share")} disabled={!!busy || !!message.upload}>
                    {busy === "share" ? t("chats.opening") : t("common.share")}
                  </button>
                ) : null}
              </div>
            ) : null}
          </footer>
        </div>
      </div>
      {warning && item.filename ? <RiskyFileDialog name={item.filename} onCancel={() => setWarning(undefined)} onConfirm={() => void save(warning)} /> : null}
    </div>
  );
}

function Chevron({ up = false }: { up?: boolean }) {
  return (
    <svg width="22" height="22" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round">
      <path d={up ? "m6 15 6-6 6 6" : "m6 9 6 6 6-6"} />
    </svg>
  );
}
