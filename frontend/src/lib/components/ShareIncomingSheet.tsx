import { useEffect, useRef, useState } from "react";
import { mediaClock } from "#lib/chat-media";
import { chatFileSizeError, formatBytes, type PreparedChatFile } from "#lib/chat-files";
import { MAX_POST_FILE_BYTES, MAX_POST_VIDEO_SOURCE_BYTES } from "#lib/post-media-limits";
import { makeDocumentPreview } from "#lib/document-preview";
import { avatarSrc } from "#lib/media";
import { personById } from "#lib/demo";
import { t } from "#lib/i18n";
import {
  allowsEvent, isEventPage, shareItemCount, shareList, type IncomingShare, type SharedItemKind, type ShareTarget,
} from "#lib/share-intake";
import { cancelRecording, clearPreview, showingChat, startRecording, stopRecording, useVoice } from "#lib/voice-session";
import BottomSheet from "./BottomSheet";
import Icon from "./Icon";
import ActionIcon from "./ActionIcon";
import "./ShareIncomingSheet.css";

export type ShareDestination = "chat" | "post" | "event";

interface Props {
  share: IncomingShare;
  /** Sendable chats, most recent message first (`shareTargets`). */
  targets: ShareTarget[];
  /** A chat to select at first (none on the web: the browser has no direct-share row). */
  suggestedChat?: string;
  onClose: () => void;
  /** Send to a chat with the optional message and voice message. */
  onChat: (chatIds: string[], message: string, voice?: PreparedChatFile) => string[] | void | Promise<string[] | void>;
  guest?: boolean;
  /** Guests send files only where the plans allow it. */
  filesLocked?: boolean;
  onPost: () => void;
  onEvent: () => void;
}

const KIND_LABEL = {
  link: "shareIn.itemLink", text: "shareIn.itemText", image: "shareIn.itemPhoto", video: "shareIn.itemVideo", pdf: "shareIn.itemPdf", file: "shareIn.itemFile",
} as const satisfies Record<SharedItemKind, string>;
const TARGET_KIND = { direct: "shareIn.kindDirect", group: "shareIn.kindGroup", channel: "shareIn.kindChannel" } as const;

function hostOf(link: string) {
  try { return new URL(link).hostname.replace(/^www\./, ""); } catch { return link; }
}

function shareFileError(entry: IncomingShare["files"][number]) {
  const { file, kind, name } = entry;
  if (kind === "image") return file.size > MAX_POST_FILE_BYTES ? t("shareIn.tooLarge", { name }) : undefined;
  if (kind === "video") return file.size > MAX_POST_VIDEO_SOURCE_BYTES ? t("shareIn.tooLarge", { name }) : undefined;
  return chatFileSizeError(file);
}

function ShareFilePreview({ entry }: { entry: IncomingShare["files"][number] }) {
  const [preview, setPreview] = useState<{ url: string; pages?: number }>();
  useEffect(() => {
    let disposed = false;
    let url: string | undefined;
    const show = (blob: Blob, pages?: number) => {
      if (disposed) return;
      url = URL.createObjectURL(blob);
      setPreview({ url, pages });
    };
    if (!shareFileError(entry)) {
      if (entry.kind === "image") show(entry.file);
      else if (entry.kind === "pdf") {
        void makeDocumentPreview(entry.file, entry.name, entry.mimeType).then((result) => {
          if (result) show(result.thumbnail, result.pages);
        }, () => {});
      }
    }
    return () => {
      disposed = true;
      if (url) URL.revokeObjectURL(url);
    };
  }, [entry]);

  return (
    <li className="share-incoming-file" data-kind={entry.kind}>
      {preview ? <img src={preview.url} alt="" /> : <span className="share-incoming-file-mark" aria-hidden="true"><Icon name={entry.kind === "video" ? "camera" : "attachment"} width={18} height={18} /></span>}
      <span><strong>{entry.name}</strong><small>{[
        t(KIND_LABEL[entry.kind]), formatBytes(entry.file.size), preview?.pages ? t("chats.pageCount", { count: preview.pages }) : undefined,
      ].filter(Boolean).join(" · ")}</small></span>
    </li>
  );
}

/**
 * "Share to SocialHub": what another app shared (a link, text, photos, videos, PDFs, files) and
 * where it goes: a chat (one list of 1:1 chats, groups and community channels, most recent first,
 * with a search on top; once one is chosen, a message field, a microphone for a voice message and
 * Send stay at the bottom), a new post, or a new event from a link
 * (docs/specs/share-extension.md). Apple: apple/SocialHub/Sources/Features/Share/ShareSheetView.swift.
 */
export default function ShareIncomingSheet({ share, targets, suggestedChat, onClose, onChat, onPost, onEvent, guest, filesLocked }: Props) {
  const canCreateEvent = !guest && allowsEvent(share);
  const eventPage = canCreateEvent && isEventPage(share.url);
  const [query, setQuery] = useState("");
  const [chosen, setChosen] = useState<string[]>(suggestedChat ? [suggestedChat] : []);
  const voiceRecordingFromSheet = useRef(false);
  const [failure, setFailure] = useState<string>();
  const [retryVoice, setRetryVoice] = useState<PreparedChatFile>();
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(false);
  const blocked = share.files.map(shareFileError).find(Boolean)
    ?? (filesLocked && share.files.length ? t("chats.attachLockedGuest") : undefined);
  const list = shareList(targets, query);
  const voices = useVoice();
  const recording = voiceRecordingFromSheet.current && voices.live?.chatId === chosen[0] ? voices.live : undefined;
  const chosenTarget = targets.find((target) => target.id === chosen[0]);

  // The app's recording pill stays hidden while the sheet shows the recording.
  useEffect(() => (recording ? showingChat(recording.chatId) : undefined), [recording?.chatId]);
  // A recording started here never outlives the sheet.
  useEffect(() => () => { if (voiceRecordingFromSheet.current) cancelRecording(); }, []);

  const count = shareItemCount(share);

  async function send() {
    if (!chosen.length || busy || blocked) return;
    setBusy(true);
    try {
      let voice = retryVoice;
      if (recording) {
        const preview = await stopRecording();
        voiceRecordingFromSheet.current = false;
        if (!preview) return;
        voice = preview.prepared;
        // Sent from here, not left as the chat's draft.
        await clearPreview(chosen[0]);
      }
      const failed = await onChat(chosen, message.trim(), voice);
      if (failed?.length) {
        setChosen(failed);
        setRetryVoice(voice);
        setFailure(t("shareIn.sendFailed", { name: targets.filter(({ id }) => failed.includes(id)).map(({ title }) => title).join(", ") }));
      }
    } finally { setBusy(false); }
  }

  function choose(target: string) {
    if (recording) { cancelRecording(); voiceRecordingFromSheet.current = false; }
    setChosen((previous) => previous.includes(target) ? previous.filter((id) => id !== target) : [...previous, target]);
  }

  function record() {
    if (!chosenTarget || busy) return;
    voiceRecordingFromSheet.current = true;
    void startRecording(chosenTarget.id, chosenTarget.title).then((started) => { if (!started) voiceRecordingFromSheet.current = false; });
  }

  const chatButton = (target: ShareTarget) => {
    const person = target.personId ? personById(target.personId) : undefined;
    const selected = chosen.includes(target.id);
    const kind = t(TARGET_KIND[target.kind]);
    return (
      <li key={target.id}>
        <button type="button" className="share-incoming-chat" data-chat-id={target.id} aria-pressed={selected}
          aria-label={t("shareIn.a11yChat", { title: target.title, kind })} disabled={busy || !!blocked || !!failure}
          onClick={() => choose(target.id)}>
          <span className="share-incoming-avatar" data-kind={target.kind}>
            {person ? <img src={avatarSrc(person)} alt="" /> : target.avatar ? <img src={target.avatar} alt="" /> : target.kind === "channel" ? <Icon name="chats" width={22} height={22} /> : <ActionIcon name="group" size={22} />}
            {selected && <b aria-hidden="true"><ActionIcon name="select" size={14} /></b>}
          </span>
          <span className="share-incoming-chat-text">
            <strong>{target.title}</strong>
            <small>{[kind, target.subtitle].filter(Boolean).join(" · ")}</small>
          </span>
        </button>
      </li>
    );
  };

  const choices: { key: ShareDestination; icon: string; label: string; action?: () => void }[] = [
    { key: "chat", icon: "chats", label: t("shareIn.toChat") },
  ];
  if (!guest) choices.push({ key: "post", icon: "posts", label: t("shareIn.toPost"), action: onPost });
  if (canCreateEvent) choices.push({ key: "event", icon: "events", label: t("shareIn.toEvent"), action: onEvent });

  const footer = chosen.length > 0 && !blocked ? <>
      {failure && <p className="share-incoming-note" role="alert">{failure}</p>}
      {chosen.length > 1 && <p className="share-incoming-note">{t("shareIn.sentSeparately")}</p>}
      <div className="share-incoming-compose" data-recording={recording ? "" : undefined}>
        {recording ? <>
          <button type="button" className="share-incoming-round" aria-label={t("chats.a11yCancelRecording")} disabled={busy}
            onClick={() => { cancelRecording(); voiceRecordingFromSheet.current = false; }}>
            <ActionIcon name="delete" size={20} />
          </button>
          <span className="share-incoming-recording" role="timer" aria-label={t("chats.a11yRecordingTime")}>
            <i aria-hidden="true" /> {mediaClock(recording.elapsed)}
          </span>
        </> : <textarea rows={1} value={message} disabled={busy || !!failure} placeholder={t("shareIn.message")} aria-label={t("shareIn.message")}
            onChange={(event) => setMessage(event.currentTarget.value)} />}
        {!guest && !failure && !recording && !message.trim() && typeof MediaRecorder !== "undefined" && !!navigator.mediaDevices?.getUserMedia && <button type="button" className="share-incoming-round share-incoming-mic"
          aria-label={t("chats.a11yRecordVoice")} disabled={busy} onClick={record}>
          <svg width="22" height="22" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
            <rect x="9" y="3" width="6" height="11" rx="3" />
            <path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21" />
          </svg>
        </button>}
        <button type="button" className="button share-incoming-send" disabled={busy || recording?.phase === "starting"} onClick={() => void send()}>
          {busy ? t("shareIn.sending") : failure ? t("common.retry") : chosen.length > 1 ? t("shareIn.sendToCount", { count: chosen.length }) : t("common.send")}
        </button>
      </div>
    </> : undefined;

  return (
    <BottomSheet heading={t("shareIn.title")} className="share-incoming-sheet" onClose={() => { if (recording) cancelRecording(); onClose(); }} closeDisabled={busy}
      footer={footer} data-component="ShareIncomingSheet">
      <section className="share-incoming-preview" aria-label={t("shareIn.items", { count })}>
        <small>{t("shareIn.items", { count })}</small>
        <ul>
          {share.url && <li className="share-incoming-link" data-kind="link">
            <ActionIcon name="unlink" size={18} />
            <span><strong>{share.title ?? hostOf(share.url)}</strong><small>{hostOf(share.url)}</small></span>
          </li>}
          {share.text && <li className="share-incoming-text" data-kind="text"><p>{share.text}</p></li>}
          {share.files.map((entry, index) => <ShareFilePreview key={index} entry={entry} />)}
        </ul>
      </section>

      <div className="share-incoming-choices" role="group" aria-label={t("shareIn.a11yDestinations")}>
        {choices.map((choice) => (
          <button key={choice.key} type="button" aria-pressed={choice.key === "chat"} data-destination={choice.key}
            disabled={!!blocked || busy || !!failure}
            onClick={choice.action}>
            <Icon name={choice.icon} width={22} height={22} />
            <span>{choice.label}</span>
          </button>
        ))}
      </div>
      {eventPage && <p className="share-incoming-badge" data-testid="share-event-page"><Icon name="events" width={16} height={16} /> {t("shareIn.eventPage")}</p>}

      {blocked ? <p className="share-incoming-note" role="alert">{blocked}</p> : <div className="share-incoming-pane" data-pane="chat">
        <label className="share-incoming-search">
          <Icon name="search" width={18} height={18} />
          <input type="search" value={query} placeholder={t("shareIn.search")} aria-label={t("shareIn.search")}
            onChange={(event) => setQuery(event.currentTarget.value)} />
        </label>
        {!targets.length ? <p className="share-incoming-note">{t("shareIn.noChats")}</p>
          : query.trim() && !list.length ? <p className="share-incoming-note" role="status">{t("shareIn.noResults", { query: query.trim() })}</p>
          : null}
        {list.length > 0 && <ul className="share-incoming-chats" aria-label={t("shareIn.search")}>{list.map(chatButton)}</ul>}
      </div>}
    </BottomSheet>
  );
}
