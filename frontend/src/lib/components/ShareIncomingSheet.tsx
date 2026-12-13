import { useEffect, useId, useMemo, useState } from "react";
import { avatarSrc } from "#lib/media";
import { personById } from "#lib/demo";
import { t } from "#lib/i18n";
import {
  allowsEvent, composedText, isEventPage, shareItemCount, shareSections, type IncomingShare, type SharedItemKind, type ShareTarget,
} from "#lib/share-intake";
import BottomSheet from "./BottomSheet";
import Icon from "./Icon";
import ActionIcon from "./ActionIcon";
import "./ShareIncomingSheet.css";

export type ShareDestination = "chat" | "post" | "event";

interface Props {
  share: IncomingShare;
  /** Sendable chats in list order (`shareTargets(chatListOrder(...))`). */
  targets: ShareTarget[];
  /** A chat to suggest first (none on the web: the browser has no direct-share row). */
  suggestedChat?: string;
  onClose: () => void;
  /** Send to a chat with the optional message. */
  onChat: (chatId: string, message: string) => void | Promise<void>;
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

/** Photo thumbnails for the preview (object URLs released on unmount). */
function useThumbnails(share: IncomingShare) {
  const urls = useMemo(() => share.files.map((entry) => entry.kind === "image" && entry.file.size ? URL.createObjectURL(entry.file) : undefined), [share]);
  useEffect(() => () => { for (const url of urls) if (url) URL.revokeObjectURL(url); }, [urls]);
  return urls;
}

/**
 * "Share to SocialHub": what another app shared (a link, text, photos, videos, PDFs, files) and
 * where it goes: a chat (suggested and recent chats, a search over 1:1 chats, groups and community
 * channels, an optional message), a new post, or a new event from a link
 * (docs/specs/share-extension.md). Apple: apple/SocialHub/Sources/Features/Share/ShareSheetView.swift.
 */
export default function ShareIncomingSheet({ share, targets, suggestedChat, onClose, onChat, onPost, onEvent }: Props) {
  const id = useId();
  const eventPage = isEventPage(share.url);
  const [destination, setDestination] = useState<ShareDestination>(eventPage ? "event" : "chat");
  const [query, setQuery] = useState("");
  const [chosen, setChosen] = useState<string | undefined>(suggestedChat);
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(false);
  const thumbnails = useThumbnails(share);
  const sections = shareSections(targets, suggestedChat, query);
  const count = shareItemCount(share);
  const text = composedText(share);

  async function send() {
    if (!chosen || busy) return;
    setBusy(true);
    try { await onChat(chosen, message.trim()); } finally { setBusy(false); }
  }

  const chatButton = (target: ShareTarget) => {
    const person = target.personId ? personById(target.personId) : undefined;
    const selected = chosen === target.id;
    const kind = t(TARGET_KIND[target.kind]);
    return (
      <li key={target.id}>
        <button type="button" className="share-incoming-chat" data-chat-id={target.id} aria-pressed={selected}
          aria-label={t("shareIn.a11yChat", { title: target.title, kind })} disabled={busy}
          onClick={() => setChosen(selected ? undefined : target.id)}>
          <span className="share-incoming-avatar" data-kind={target.kind}>
            {person ? <img src={avatarSrc(person)} alt="" /> : target.kind === "channel" ? <Icon name="chats" width={22} height={22} /> : <ActionIcon name="group" size={22} />}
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

  const choices: { key: ShareDestination; icon: string; label: string; disabled?: boolean }[] = [
    { key: "chat", icon: "chats", label: t("shareIn.toChat") },
    { key: "post", icon: "posts", label: t("shareIn.toPost") },
    { key: "event", icon: "events", label: t("shareIn.toEvent"), disabled: !allowsEvent(share) },
  ];

  const footer = destination === "chat"
    ? <button type="button" className="button share-incoming-send" disabled={!chosen || busy} onClick={() => void send()}>
        {busy ? t("shareIn.sending") : t("common.send")}
      </button>
    : <button type="button" className="button share-incoming-continue" onClick={destination === "post" ? onPost : onEvent}>
        {t("shareIn.openComposer")}
      </button>;

  return (
    <BottomSheet heading={t("shareIn.title")} className="share-incoming-sheet" onClose={onClose} closeDisabled={busy}
      footer={footer} data-component="ShareIncomingSheet">
      <section className="share-incoming-preview" aria-label={t("shareIn.items", { count })}>
        <small>{t("shareIn.items", { count })}</small>
        <ul>
          {share.url && <li className="share-incoming-link" data-kind="link">
            <ActionIcon name="unlink" size={18} />
            <span><strong>{share.title ?? hostOf(share.url)}</strong><small>{hostOf(share.url)}</small></span>
          </li>}
          {share.text && <li className="share-incoming-text" data-kind="text"><p>{share.text}</p></li>}
          {share.files.map((entry, index) => (
            <li key={index} className="share-incoming-file" data-kind={entry.kind}>
              {thumbnails[index] ? <img src={thumbnails[index]} alt="" /> : <span className="share-incoming-file-mark" aria-hidden="true"><Icon name={entry.kind === "video" ? "camera" : "attachment"} width={18} height={18} /></span>}
              <span><strong>{entry.name}</strong><small>{t(KIND_LABEL[entry.kind])}</small></span>
            </li>
          ))}
        </ul>
      </section>

      <div className="share-incoming-choices" role="group" aria-label={t("shareIn.a11yDestinations")}>
        {choices.map((choice) => (
          <button key={choice.key} type="button" aria-pressed={destination === choice.key} data-destination={choice.key}
            disabled={choice.disabled || busy} title={choice.disabled ? t("shareIn.eventOnlyLinks") : undefined}
            onClick={() => setDestination(choice.key)}>
            <Icon name={choice.icon} width={22} height={22} />
            <span>{choice.label}</span>
          </button>
        ))}
      </div>
      {eventPage && <p className="share-incoming-badge" data-testid="share-event-page"><Icon name="events" width={16} height={16} /> {t("shareIn.eventPage")}</p>}

      {destination === "chat" && <div className="share-incoming-pane" data-pane="chat">
        <label className="share-incoming-search">
          <Icon name="search" width={18} height={18} />
          <input type="search" value={query} placeholder={t("shareIn.search")} aria-label={t("shareIn.search")}
            onChange={(event) => setQuery(event.currentTarget.value)} />
        </label>
        {!targets.length ? <p className="share-incoming-note">{t("shareIn.noChats")}</p>
          : query.trim() && !sections.recent.length ? <p className="share-incoming-note" role="status">{t("shareIn.noResults", { query: query.trim() })}</p>
          : null}
        {sections.suggested.length > 0 && <>
          <h3 id={`${id}-suggested`}>{t("shareIn.suggested")}</h3>
          <ul className="share-incoming-chats" aria-labelledby={`${id}-suggested`}>{sections.suggested.map(chatButton)}</ul>
        </>}
        {sections.recent.length > 0 && <>
          {!query.trim() && <h3 id={`${id}-recent`}>{t("shareIn.recent")}</h3>}
          <ul className="share-incoming-chats" aria-labelledby={query.trim() ? undefined : `${id}-recent`} aria-label={query.trim() ? t("shareIn.search") : undefined}>
            {sections.recent.map(chatButton)}
          </ul>
        </>}
        <label className="share-incoming-message">
          <span>{t("shareIn.message")}</span>
          <textarea rows={2} value={message} disabled={busy} onChange={(event) => setMessage(event.currentTarget.value)} />
        </label>
      </div>}
      {destination === "post" && <div className="share-incoming-pane" data-pane="post">
        <p className="share-incoming-note">{t("shareIn.postHint")}</p>
        {text && <blockquote>{text}</blockquote>}
      </div>}
      {destination === "event" && <div className="share-incoming-pane" data-pane="event">
        <p className="share-incoming-note">{t("shareIn.eventHint")}</p>
      </div>}
    </BottomSheet>
  );
}
