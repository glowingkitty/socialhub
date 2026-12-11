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

import { ChatPhotoProtectionNotice, isStrangerPhoto, useChatPhotoProtection, useStrangerPhotoSetting } from "./ChatPhotoProtection";

interface Props {
  chat: Conversation;
  messageId: string;
  index: number;
  onClose: () => void;
}

export default function ChatMediaViewer({ chat, messageId, index, onClose }: Props) {
  useStore();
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
    if (entry && protectStrangers && isStrangerPhoto(entry.message, entry.index)) return undefined;
    return entry ? chatMediaUrl(chat, entry.message, entry.index, "thumb").url : undefined;
  };
  return (
    <Modal aria-label="Fullscreen chat media" onClose={() => dismiss()} animateOpening={false} className="media-viewer chat-media-viewer" data-component="PostMediaViewer" data-viewer="chat">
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
  const protection = useChatPhotoProtection(chat.id, message, index, full.url ?? feed.url ?? thumb.url);
  const sender = message.authorId === "me" ? "You" : personById(message.authorId).name;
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
    if (!element || !full.url) return;
    void element.play().catch(() => undefined);
    return () => element.pause();
  }, [full.url]);

  async function save(action: "download" | "share") {
    setWarning(undefined);
    setBusy(action);
    try {
      if (action === "download") await downloadChatMedia(chat, message, index);
      else await shareChatMedia(chat, message, index);
    } catch (error) {
      const reason = (error as Error).message;
      if ((error as Error).name !== "AbortError") notify(/requested/.test(reason) ? "Requested from your other device. Try again once it’s there."
        : /unavailable/.test(reason) ? "Not available on this device. Open on your phone." : /^410\b|expired/.test(reason) ? "This has expired." : "That didn’t work. Try again.");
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
      <div ref={gesture.stage} {...(item.kind === "file" ? {} : gesture.stageHandlers)} className="stage" data-document={item.kind === "file" || undefined} role="group" aria-label="Fullscreen media surface" tabIndex={-1} data-component="PostMediaViewer">
        <div ref={gesture.reel} className="viewer-reel">
          <div className="viewer-media">
            {expired ? (
              <p className="cmv-expired" data-component="ChatMediaViewer">This {item.kind === "video" ? "video" : item.kind === "file" ? "file" : "photo"} has expired.</p>
            ) : waiting === "tap" ? (
              <button type="button" className="cmv-expired cmv-download" onClick={() => allowMedia(chat, message, index)} data-component="ChatMediaViewer">Tap to download</button>
            ) : waiting === "requested" ? (
              <p className="cmv-expired" role="status" data-component="ChatMediaViewer">Requested · waiting for your other device</p>
            ) : waiting === "unavailable" ? (
              <p className="cmv-expired" role="status" data-component="ChatMediaViewer">Not available on this device. Open on your phone.</p>
            ) : item.kind === "file" && !pdf ? (
              <section className="cmv-pdf" aria-label={item.filename ?? "Document"}>
                {thumb.url ? <div className="cmv-pdf-page"><img src={thumb.url} alt={`Preview of ${item.filename ?? "document"}`} /></div>
                  : <p role="status">{thumb.state === "failed" ? "Preview unavailable. Use Download to open the file." : "Opening preview…"}</p>}
              </section>
            ) : pdf ? (
              full.url ? <ChatPdfViewer key={full.url} url={full.url} name={item.filename ?? "PDF"} />
                : <p className="cmv-expired" role="status" data-component="ChatMediaViewer">{full.state === "failed" ? "This PDF couldn’t be loaded. Try Download." : "Opening PDF…"}</p>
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
                aria-label="Chat video"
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
                alt={item.filename ? `Photo ${item.filename}` : "Photo"}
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
        <button className="viewer-close" type="button" aria-label="Close fullscreen media" onClick={dismiss}>×</button>
        {item.kind !== "file" && onPrevious && <button className="viewer-previous" type="button" aria-label="Previous media" onClick={() => gesture.navigate(-1)}><Chevron up /></button>}
        {item.kind !== "file" && onNext && <button className="viewer-next" type="button" aria-label="Next media" onClick={() => gesture.navigate(1)}><Chevron /></button>}
        <div className="viewer-bottom">
          {item.kind === "video" && !expired ? (
            <div className="viewer-playback">
              <button type="button" aria-label={playing ? "Pause video" : "Play video"} onClick={togglePlayback}>
                <span aria-hidden="true">{playing ? "Ⅱ" : "▶"}</span>
              </button>
              <span className="viewer-time" aria-hidden="true">{mediaClock(time.time)}</span>
              <input aria-label="Video progress" type="range" min={0} max={time.duration || 1} step={0.01} value={time.time}
                disabled={!time.duration} onChange={(event) => { if (video.current) video.current.currentTime = event.currentTarget.valueAsNumber; }} />
              <span className="viewer-time" aria-hidden="true">{mediaClock(time.duration)}</span>
              <button className="sound" type="button" aria-label={muted ? "Unmute video" : "Mute video"}
                onClick={() => { if (video.current) video.current.muted = !muted; setMuted(!muted); }}>
                {muted ? "Sound off" : "Sound on"}
              </button>
            </div>
          ) : null}
          <footer className="cmv-footer" data-component="ChatMediaViewer">
            <div className="cmv-meta">
              <strong>{item.kind === "file" ? item.filename ?? "Document" : sender}</strong>
              <small>{item.kind === "file" ? `${sender} · ` : ""}{message.time}{count > 1 ? ` · ${position + 1} of ${count}` : ""}</small>
              {message.text ? <p>{message.text}</p> : null}
              {message.expiry?.policy.kind === "timed" && <MediaExpiryTile message={message} onExpire={dismiss} />}
              {message.expiry?.policy.kind === "once" && <small>Browsers can’t prevent screenshots or screen recordings.</small>}
            </div>
            {!expired && !message.expiry && !protection.covered ? (
              <div className="cmv-actions">
                <button type="button" className="button" onClick={() => requestSave("download")} disabled={!!busy || !!message.upload}>
                  {busy === "download" ? "Saving…" : "Download"}
                </button>
                {canShareFiles() ? (
                  <button type="button" className="button" onClick={() => requestSave("share")} disabled={!!busy || !!message.upload}>
                    {busy === "share" ? "Opening…" : "Share"}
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
