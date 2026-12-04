import MediaThumbnail from "./MediaThumbnail";
/**
 * Photos and videos in a chat bubble (docs/specs/chat-media.md). Each tile has its final shape
 * from the start (one item: its own aspect ratio; several: a grid of squares, "+N" on the last
 * of four), shows the blurred preview from the message until the decrypted thumb arrives, a play
 * icon and the duration on videos, the sender's upload progress or "Not sent · Retry", and
 * "Expired" once the server no longer keeps the media (CHAT_RETENTION_DAYS).
 * Apple: `ChatMediaGridView` in `ChatMediaViews.swift`.
 */
import { useEffect, useRef, useState } from "react";
import { useStore } from "#lib/store";
import { CHAT_MEDIA_DAYS, chatMediaUrl, isVisual, mediaClock, retryChatMedia } from "#lib/chat-media";
import type { Conversation, Message } from "#lib/types";
import "./ChatMediaGrid.css";

interface Props {
  chat: Conversation;
  message: Message;
  /** Opens the full-screen viewer at this item. */
  onOpen: (index: number) => void;
  /** The sender's failed upload: try again. */
  onRetry?: () => void;
}

const SHOWN = 4;

function Tile({ chat, message, index, position, total, onOpen, more }: { chat: Conversation; message: Message; index: number; position: number; total: number; onOpen: () => void; more: number }) {
  const item = message.media![index];
  const image = useRef<HTMLImageElement>(null);
  const [retina, setRetina] = useState(false);
  const thumb = chatMediaUrl(chat, message, index, "thumb");
  const full = item.kind === "image" ? chatMediaUrl(chat, message, index, "full", true) : undefined;
  const feed = retina && !full?.url ? chatMediaUrl(chat, message, index, "feed") : undefined;
  const sharp = full?.url ?? feed?.url ?? thumb.url;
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
  const label = `${item.kind === "video" ? `Video${item.duration ? ` (${mediaClock(item.duration)})` : ""}` : "Photo"} ${position + 1} of ${total}`;
  if (thumb.state === "expired") {
    return (
      <div className="cm-tile expired" role="img" aria-label={`${label}, expired`} data-component="ChatMediaGrid">
        <span data-component="ChatMediaGrid">Expired</span>
      </div>
    );
  }
  return (
    // The same thumbnail as posts: tap opens the viewer, a pinch opens it with the zoom carrying on.
    <MediaThumbnail className="cm-tile" aria-label={`Open ${label.charAt(0).toLowerCase()}${label.slice(1)}`} onOpen={onOpen}
      style={item.blur ? { backgroundImage: `url("${item.blur}")` } : undefined} data-state={loaded ? "ready" : thumb.state} data-component="ChatMediaGrid">
      {sharp ? <img ref={image} src={sharp} alt="" draggable={false} onLoad={() => setLoaded(true)} data-component="ChatMediaGrid" /> : null}
      {thumb.state === "failed" ? (
        <span className="cm-failed" data-component="ChatMediaGrid">Couldn’t load</span>
      ) : null}
      {item.kind === "video" ? (
        <>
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

export default function ChatMediaGrid({ chat, message, onOpen, onRetry }: Props) {
  useStore();
  // Photos and videos only (voice messages and files: ChatFiles), with their index in the message.
  const visual = (message.media ?? []).map((item, index) => ({ item, index })).filter(({ item }) => isVisual(item));
  const media = visual.map(({ item }) => item);
  if (!media.length) return null;
  const single = media.length === 1;
  const shown = visual.slice(0, SHOWN);
  const ratio = single ? Math.min(2, Math.max(0.5, media[0].width / media[0].height)) : 1;
  const upload = message.upload;
  const expired = visual.some(({ index }) => chatMediaUrl(chat, message, index, "thumb").state === "expired");
  const failed = visual.some(({ index }) => chatMediaUrl(chat, message, index, "thumb").state === "failed");
  return (
    <div className="cm" data-component="ChatMediaGrid">
      <div className={["cm-grid", single ? "single" : "multi"].join(" ")} data-count={Math.min(media.length, SHOWN)}
        style={single ? { aspectRatio: `${ratio}` } : undefined} data-component="ChatMediaGrid">
        {shown.map(({ index }, position) => (
          <Tile key={index} chat={chat} message={message} index={index} position={position} total={media.length} onOpen={() => onOpen(index)}
            more={position === SHOWN - 1 ? media.length - SHOWN : 0} />
        ))}
        {upload ? (
          <div className="cm-upload" role="status" data-phase={upload.phase} data-component="ChatMediaGrid">
            {upload.phase === "failed" ? (
              <button type="button" onClick={onRetry} data-component="ChatMediaGrid">Not sent · Retry</button>
            ) : (
              <span data-component="ChatMediaGrid">
                {upload.phase === "preparing" ? "Preparing…" : upload.phase === "sending" ? "Sending…"
                  : `Uploading ${upload.total ? Math.round((100 * upload.done) / upload.total) : 0}%`}
              </span>
            )}
            {upload.phase === "uploading" ? (
              <progress max={upload.total || 1} value={upload.done} aria-label="Upload progress" data-component="ChatMediaGrid" />
            ) : null}
          </div>
        ) : null}
      </div>
      {expired ? (
        <small className="cm-note" data-component="ChatMediaGrid">Photos and videos in chats are kept for {CHAT_MEDIA_DAYS} days.</small>
      ) : failed ? (
        <button type="button" className="cm-retry" onClick={() => visual.forEach(({ index }) => retryChatMedia(chat, message, index))} data-component="ChatMediaGrid">
          Couldn’t load · Try again
        </button>
      ) : null}
    </div>
  );
}
