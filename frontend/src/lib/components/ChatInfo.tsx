import { messageTime } from "#lib/message-presentation";
/**
 * Chat info (owner, 5 Dec 2026, like Telegram's chat info): "…" in a chat's header opens it full
 * screen in place of the chat, with Back to the chat. At the top the person's picture and name
 * (tap: their profile), then Clear chat (for you only, after a confirmation) and Block, then tabs
 * with everything shared in the chat, all from the chat history on this device (decrypted
 * locally): Media (photos and videos, tap: the full-screen viewer), Files, Voice messages and
 * Links, each with its own empty state. Under Clear chat: Disappearing messages (6 Dec 2026). Group chats get the same page without Block.
 * Apple: `ChatInfoView.swift` (same order, wording and empty states).
 */
import { friendlyError } from "#lib/backend/errors";
import { useState, type KeyboardEvent } from "react";
import { useStore } from "#lib/store";
import { notify, personById } from "#lib/demo";
import { chatAvatar } from "#lib/group-chats";
import { chatMediaUrl, mediaClock } from "#lib/chat-media";
import { chatInfoLinks, chatInfoItems, linksIn, type ChatInfoTab, CHAT_INFO_TABS, CHAT_INFO_EMPTY } from "#lib/chat-info";
import type { Conversation, Message } from "#lib/types";
import Icon from "./Icon";
import { FileRow, Voice } from "./ChatFiles";
import { ConfirmSheet } from "./ProfileHeader";
import "./ProfileHeader.css";
import "./ChatFiles.css";
import "./ChatInfo.css";
import { encryptionSentence, UPGRADE_HINT } from "#lib/encryption-label";
import { CommunityReviewNotice } from "./CommunityReviewSettings";
import { readReceiptNote } from "#lib/chat-receipts";
import { disappearingLabel } from "#lib/disappearing";
import { t, useLanguage } from "#lib/i18n";

import { ChatPhotoProtectionNotice, communityMediaProtected, useChatPhotoProtection } from "./ChatPhotoProtection";

interface Props {
  chat: Conversation;
  /** One-to-one chats: blocking is offered (groups: no). */
  canBlock: boolean;
  blocked: boolean;
  onBack: () => void;
  onOpenProfile: () => void;
  onOpenMedia: (message: Message, index: number, gallery?: Message[]) => void;
  olderPage?: (before: string) => Promise<Message[]>;
  onClear: () => void;
  onBlock: () => Promise<void>;
  onUnblock: () => Promise<void>;
  /** Previews: the tab shown first. */
  initialTab?: ChatInfoTab;
  /** Account chats: say how the chat is encrypted (lib/encryption-label.ts); demo chats: no. */
  live?: boolean;
  /** Disappearing messages (docs/specs/disappearing-messages.md): opens the picker. */
  onDisappearing: () => void;
  /**
   * Live chats: change read receipts (docs/specs/chat-receipts.md). One-to-one: true/false for
   * this chat, null to follow the default; groups (admins): true/false for everyone.
   */
  onReadReceipts?: (on: boolean | null) => Promise<void>;
}

export default function ChatInfo({ chat, canBlock, blocked, onBack, onOpenProfile, onOpenMedia, olderPage, onClear, onBlock, onUnblock, initialTab = "media", live = false, onDisappearing, onReadReceipts }: Props) {
  useStore();
  useLanguage();
  const [tab, setTab] = useState<ChatInfoTab>(initialTab);
  const [asking, setAsking] = useState(false);
  const [busy, setBusy] = useState(false);
  const first = chat.title.trim().split(/\s+/)[0] || chat.title;
  const [history, setHistory] = useState<{ before?: string; items: Message[]; end: boolean }>({ items: [], end: false });
  const [loadingOlder, setLoadingOlder] = useState(false);
  const gallery = history.items.length ? [...history.items, ...chat.messages] : chat.messages;
  const sharedChat = history.items.length ? { ...chat, messages: gallery } : chat;
  const items = chatInfoItems(sharedChat);
  const links = chatInfoLinks(sharedChat);
  async function loadOlder() {
    const before = history.before ?? chat.messages[0]?.id;
    if (!before || !olderPage || loadingOlder) return;
    setLoadingOlder(true);
    try {
      const page = await olderPage(before);
      const older = page.filter(message => message.media?.length || linksIn(message.text).length);
      setHistory({ before: page[0]?.id, items: [...older, ...history.items], end: page.length < 40 });
    } catch (error) {
      notify(friendlyError(error, t("chats.messageUpdateError")));
    } finally { setLoadingOlder(false); }
  }
  const counts: Record<ChatInfoTab, number> = { media: items.media.length, files: items.files.length, voice: items.voice.length, links: links.length };

  function keys(event: KeyboardEvent<HTMLDivElement>) {
    const index = CHAT_INFO_TABS.findIndex(({ id }) => id === tab);
    const next = event.key === "ArrowRight" ? index + 1 : event.key === "ArrowLeft" ? index - 1 : event.key === "Home" ? 0 : event.key === "End" ? CHAT_INFO_TABS.length - 1 : null;
    if (next === null) return;
    event.preventDefault();
    const id = CHAT_INFO_TABS[(next + CHAT_INFO_TABS.length) % CHAT_INFO_TABS.length].id;
    setTab(id);
    event.currentTarget.querySelector<HTMLButtonElement>(`[data-tab="${id}"]`)?.focus();
  }

  return (
    <section className="chat-info" aria-label={t("chats.a11yChatInfoFor", { name: chat.title })} data-component="ChatInfo">
      <header className="ci-top" data-component="ChatInfo">
        <button type="button" className="ci-back" onClick={onBack} aria-label={t("chats.a11yBackToChatWith", { name: chat.title })} data-component="ChatInfo">
          <Icon name="back" />
          <span data-component="ChatInfo">{t("chats.backChat")}</span>
        </button>
      </header>
      <div className="ci-scroll" data-component="ChatInfo">
        <button type="button" className="ci-person" onClick={onOpenProfile} aria-label={canBlock ? t("chats.a11yOpenProfile", { name: chat.title }) : t("groups.a11yInfoFor", { name: chat.title })} data-component="ChatInfo">
          <img src={chatAvatar(chat)} alt="" data-component="ChatInfo" />
          <strong data-component="ChatInfo">{chat.title}</strong>
          <small data-component="ChatInfo">{canBlock ? (blocked ? t("chats.blockedState") : t("chats.viewProfile")) : t("groups.headerMembers", { count: chat.personIds.length + 1 })}</small>
        </button>

        {chat.community?.moderation?.tier === "cloud_review" ? (
          <CommunityReviewNotice policy={chat.community.moderation} />
        ) : live ? (
          <p className="ci-encryption" data-encryption={chat.postQuantum ? "post-quantum" : "classical"} data-component="ChatInfo">
            <svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true"><rect x="5" y="10.5" width="14" height="10" rx="2" fill="none" stroke="currentColor" strokeWidth="1.8" /><path d="M8.5 10.5V7.5a3.5 3.5 0 0 1 7 0v3" fill="none" stroke="currentColor" strokeWidth="1.8" /></svg>
            <span data-component="ChatInfo">
              {encryptionSentence("chat", chat.postQuantum)}
              {chat.postQuantum ? null : <small data-component="ChatInfo"> {UPGRADE_HINT}</small>}
            </span>
          </p>
        ) : null}

        {live && chat.receipts ? <ReadReceipts chat={chat} name={first} onChange={onReadReceipts} /> : null}

        <div className="ci-actions" data-component="ChatInfo">
          <button type="button" className="ci-action" disabled={!chat.messages.length} onClick={onClear} data-component="ChatInfo">
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><path d="M5 7h14M10 7V4.5h4V7m-7 0 1 12.5h8L17 7" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" /></svg>
            {t("chats.clearChat")}
          </button>
          <button type="button" className="ci-action" onClick={onDisappearing} data-testid="chat-disappearing"
            aria-label={t("chats.a11yDisappearingValue", { value: disappearingLabel(chat.disappearing) })} data-component="ChatInfo">
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><circle cx="12" cy="13" r="7.5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeDasharray="3.2 2.2" /><path d="M12 9v4.2l2.6 1.6M10 3.5h4" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" /></svg>
            {t("chats.disappearingTitle")}
            <span className="ci-value" data-component="ChatInfo">{disappearingLabel(chat.disappearing)}</span>
          </button>
          {canBlock ? (
            <button type="button" className={["ci-action", blocked ? "" : "danger"].filter(Boolean).join(" ")} disabled={busy}
              onClick={() => (blocked ? void (async () => { setBusy(true); try { await onUnblock(); } finally { setBusy(false); } })() : setAsking(true))}
              data-component="ChatInfo">
              <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><circle cx="12" cy="12" r="8" fill="none" stroke="currentColor" strokeWidth="1.8" /><path d="m6.5 6.5 11 11" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" /></svg>
              {blocked ? t("chats.unblockName", { name: first }) : t("chats.blockName", { name: first })}
            </button>
          ) : null}
        </div>

        <div className="ci-tabs" role="tablist" aria-label={t("chats.a11ySharedInChat")} onKeyDown={keys} data-component="ChatInfo">
          {CHAT_INFO_TABS.map(({ id, labelKey }) => (
            <button key={id} type="button" role="tab" id={`ci-tab-${id}`} aria-controls={`ci-panel-${id}`} aria-selected={tab === id}
              tabIndex={tab === id ? 0 : -1} data-tab={id} onClick={() => setTab(id)} data-component="ChatInfo">
              {t(labelKey)}{counts[id] ? <span className="ci-count" data-component="ChatInfo"> {counts[id]}</span> : null}
            </button>
          ))}
        </div>

        <div className="ci-panel" role="tabpanel" id={`ci-panel-${tab}`} aria-labelledby={`ci-tab-${tab}`} data-tab={tab} data-component="ChatInfo">
          {counts[tab] === 0 ? (
            <div className="ci-empty" data-component="ChatInfo">
              <strong data-component="ChatInfo">{t(CHAT_INFO_EMPTY[tab].titleKey)}</strong>
              <p data-component="ChatInfo">{t(CHAT_INFO_EMPTY[tab].bodyKey)}</p>
            </div>
          ) : tab === "media" ? (
            <ul className="ci-grid" aria-label={t("chats.a11yPhotosAndVideos")} data-component="ChatInfo">
              {items.media.map(({ message, index }) => {
                return <ChatHistoryMedia key={`${message.id}:${index}`} chat={chat} message={message} index={index}
                  open={() => onOpenMedia(message, index, gallery)} />;
              })}
            </ul>
          ) : tab === "files" ? (
            <ul className="ci-list" aria-label={t("chats.infoTabFiles")} data-component="ChatInfo">
              {items.files.map(({ message, index }) => (
                <li key={`${message.id}:${index}`} data-component="ChatInfo">
                  <FileRow chat={chat} message={message} index={index} item={message.media![index]} onOpen={() => onOpenMedia(message, index, gallery)} />
                  <small className="ci-meta" data-component="ChatInfo">{metaLine(message)}</small>
                </li>
              ))}
            </ul>
          ) : tab === "voice" ? (
            <ul className="ci-list" aria-label={t("chats.infoTabVoice")} data-component="ChatInfo">
              {items.voice.map(({ message, index }) => (
                <li key={`${message.id}:${index}`} data-component="ChatInfo">
                  <Voice chat={chat} message={message} index={index} item={message.media![index]} />
                  <small className="ci-meta" data-component="ChatInfo">{metaLine(message)}</small>
                </li>
              ))}
            </ul>
          ) : (
            <ul className="ci-list ci-links" aria-label={t("chats.infoTabLinks")} data-component="ChatInfo">
              {links.map(({ url, message }) => (
                <li key={`${message.id}:${url.href}`} data-component="ChatInfo">
                  <a href={url.href} target="_blank" rel="noopener noreferrer nofollow" className="ci-link" data-component="ChatInfo">
                    <span className="ci-link-icon" aria-hidden="true" data-component="ChatInfo">{url.hostname.replace(/^www\./, "")[0]?.toUpperCase()}</span>
                    <span className="ci-link-text" data-component="ChatInfo">
                      <strong data-component="ChatInfo">{url.hostname.replace(/^www\./, "")}</strong>
                      <small data-component="ChatInfo">{url.href}</small>
                    </span>
                  </a>
                  <small className="ci-meta" data-component="ChatInfo">{metaLine(message)}</small>
                </li>
              ))}
            </ul>
          )}
          {olderPage && !history.end && <button type="button" className="button outline" disabled={loadingOlder}
            onClick={() => void loadOlder()}>{t("common.showMore")}</button>}
        </div>
      </div>
      {asking ? (
        <ConfirmSheet
          title={t("chats.blockTitle", { name: first })}
          body={t("chats.blockBody", { name: first })}
          confirm={t("chats.block")}
          danger
          onCancel={() => setAsking(false)}
          onConfirm={() => {
            setAsking(false);
            setBusy(true);
            void onBlock().finally(() => setBusy(false));
          }}
        />
      ) : null}
    </section>
  );
}

function ChatHistoryMedia({ chat, message, index, open }: {
  chat: Conversation; message: Message; index: number; open: () => void;
}) {
  const item = message.media![index];
  const thumb = chatMediaUrl(chat, message, index, "thumb");
  const [tile, setTile] = useState<HTMLDivElement | null>(null);
  const protection = useChatPhotoProtection(chat.id, message, index, thumb.url,
    communityMediaProtected(chat, message), false, tile);
  const time = messageTime(message);
  const label = message.authorId === "me"
    ? t(item.kind === "video" ? "chats.videoFromYou" : "chats.photoFromYou", { time })
    : t(item.kind === "video" ? "chats.videoFrom" : "chats.photoFrom", { name: personById(message.authorId).name, time });
  return <li data-component="ChatInfo">
    {protection.status && thumb.url ? <div ref={setTile} className="ci-thumb chat-photo-covered" aria-label={label} data-component="ChatInfo">
      <img src={thumb.url} alt="" loading="lazy" data-component="ChatInfo" />
      <ChatPhotoProtectionNotice status={protection.status} reveal={protection.reveal} />
    </div> : <button type="button" className="ci-thumb" aria-label={label} onClick={open}
      style={item.blur && !protection.covered ? { backgroundImage: `url("${item.blur}")` } : undefined} data-component="ChatInfo">
      {thumb.url ? <img src={thumb.url} alt="" loading="lazy" data-component="ChatInfo" /> : null}
      {item.kind === "video" ? <span className="ci-duration" data-component="ChatInfo">▶ {mediaClock(item.duration)}</span> : null}
    </button>}
  </li>;
}

function metaLine(message: Message) {
  return `${message.authorId === "me" ? t("chats.you") : personById(message.authorId).name.split(" ")[0]} · ${messageTime(message)}`;
}



/** Read receipts for this chat (docs/specs/chat-receipts.md; Apple `ChatReadReceiptsSection`). */
function ReadReceipts({ chat, name, onChange }: { chat: Conversation; name: string; onChange?: (on: boolean | null) => Promise<void> }) {
  const [busy, setBusy] = useState(false);
  const setting = chat.receipts!.setting;
  async function change(on: boolean | null) {
    if (!onChange) return;
    setBusy(true);
    try { await onChange(on); } finally { setBusy(false); }
  }
  const note = readReceiptNote(chat, name);
  if (setting.scope === "group") {
    return (
      <div className="ci-receipts" role="group" aria-labelledby="ci-receipts-title" data-component="ChatInfo">
        <strong id="ci-receipts-title" data-component="ChatInfo">{t("chats.readReceipts")}</strong>
        {setting.canChange ? (
          <label className="ci-toggle" data-component="ChatInfo">
            <input type="checkbox" checked={setting.on} disabled={busy || !onChange} onChange={(e) => void change(e.currentTarget.checked)} data-component="ChatInfo" />
            <span data-component="ChatInfo">{t("chats.receiptsForEveryone")}</span>
          </label>
        ) : <span data-component="ChatInfo">{setting.on ? t("chats.receiptsOnEveryone") : t("chats.receiptsOffEveryone")}</span>}
        <small data-component="ChatInfo">{note}</small>
      </div>
    );
  }
  const value = setting.chosen === null ? "default" : setting.chosen ? "on" : "off";
  const options: { id: string; label: string; on: boolean | null }[] = [
    { id: "default", label: setting.default ? t("chats.receiptsDefaultOn") : t("chats.receiptsDefaultOff"), on: null },
    { id: "on", label: t("common.on"), on: true },
    { id: "off", label: t("common.off"), on: false },
  ];
  return (
    <div className="ci-receipts" role="radiogroup" aria-labelledby="ci-receipts-title" data-component="ChatInfo">
      <strong id="ci-receipts-title" data-component="ChatInfo">{t("chats.readReceipts")}</strong>
      <div className="ci-segments" data-component="ChatInfo">
        {options.map((option) => (
          <button key={option.id} type="button" role="radio" aria-checked={value === option.id} disabled={busy || !onChange}
            onClick={() => value !== option.id && void change(option.on)} data-component="ChatInfo">{option.label}</button>
        ))}
      </div>
      <small data-component="ChatInfo">{note}</small>
    </div>
  );
}
