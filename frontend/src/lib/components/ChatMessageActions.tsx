import { useEffect, useRef, useState, type ReactNode } from "react";
import Modal from "#lib/Modal";
import ActionIcon, { type ActionIconName } from "./ActionIcon";
import FocusMenu from "./FocusMenu";
import { demo, personById } from "#lib/demo";
import { searchEmoji } from "#lib/emoji";
import { mediaClock } from "#lib/chat-media";
import type { Conversation, Message } from "#lib/types";
import { t, useLanguage } from "#lib/i18n";
import type { PlainKey } from "#lib/chat-actions";
import { requestSummary, summaryPartOf, useSharedSummary, useSummary, useSummaryModel } from "#lib/summaries";
import "./ChatMessageActions.css";

const reactions: [string, PlainKey][] = [
  ["❤️", "chats.reactionHeart"], ["👍", "chats.reactionThumbsUp"], ["😂", "chats.reactionLaugh"], ["😮", "chats.reactionWow"], ["😢", "chats.reactionSad"],
];
export const isUnsent = (message: Message) => !!message.upload && message.upload.phase !== "sent";

const canEdit = (message: Message) => !message.place && (message.canEdit ?? (message.authorId === "me" && !message.media?.length && !message.sticker && !message.deleted && !!message.sentAt && Date.now() - Date.parse(message.sentAt) < 86_400_000));
const canDelete = (message: Message) => !isUnsent(message) && (message.canDelete ?? (message.authorId === "me" && !message.deleted && !!message.sentAt && Date.now() - Date.parse(message.sentAt) < 86_400_000));
const canForward = (message: Message) => !isUnsent(message) && !message.expiry && !message.deleted;
/** Someone else's message, view-once media included. Stickers have their own Report (StickerMessage). */
const canReport = (message: Message) => message.authorId !== "me" && (!message.deleted || message.copiesDiffer) && !message.sticker && !message.system && !message.call;
const author = (message: Message) => message.authorId === "me" ? t("chats.you") : personById(message.authorId).name;

/** `reply`: the draft's "Reply to …" line above the composer. */
export function Quote({ message, reply = false, onClick }: { message?: Message; reply?: boolean; onClick: () => void }) {
  useLanguage();
  const visual = message?.media?.find((item) => item.blur && !message.expiry);
  const name = message && (!reply ? author(message) : message.authorId === "me" ? t("chats.replyToYou") : t("chats.replyTo", { name: author(message) }));
  return <button type="button" className="chat-quote" onClick={onClick} disabled={!message}>
    {visual?.blur && <img src={visual.blur} alt="" />}
    <span><strong>{message ? name : t("chats.quoteUnavailable")}</strong>
      {message && <small>{message.text.split("\n")[0] || (message.media?.length ? t("chats.media") : t("chats.messageFallback"))}</small>}
    </span>
  </button>;
}

type Dialog = "edit" | "forward" | "delete" | "clear" | "reaction";
interface WrapperProps {
  message: Message;
  checked?: boolean;
  selectingText?: boolean;
  onSelectText: () => void;
  onExitTextSelection: () => void;
  playing?: boolean;
  onSelect: () => void;
  onReply: () => void;
  onCopy: () => void;
  onSpeak?: () => void;
  onPin: () => void;
  /** Offered for other people's messages (docs/specs/report-evidence.md "Chats"). */
  onReport?: () => void;
  /** Picking your current emoji removes it; another one replaces it (one reaction per person). */
  onReact: (emoji: string) => void;
  onDialog: (kind: Exclude<Dialog, "clear">, emoji?: string) => void;
  /** The part "Summarize" works on (summaries.ts `messageSummaryPart`); offered only with an on-device model. */
  summaryPart?: string;
  /** A summary already shows (one its sender made): the entry reads "Summarize again". */
  summaryShown?: boolean;
  /** A call card: the menu holds only Summarize (no reactions, reply or delete for the whole call). */
  summaryOnly?: boolean;
  children: ReactNode;
}

/**
 * Touch long press, secondary click and the desktop hover button open the message menu.
 */
export function ChatMessageActions({ message, checked, selectingText, playing, onSelect, onSelectText, onExitTextSelection, onReply, onCopy, onSpeak, onPin, onReport, onReact, onDialog, summaryPart, summaryShown, summaryOnly, children }: WrapperProps) {
  const summaryModel = useSummaryModel();
  const summary = useSummary(summaryPart);
  const sharedSummary = useSharedSummary(message.id, summaryPart ? summaryPartOf(summaryPart) : "");
  useLanguage();
  const [menu, setMenu] = useState(false);
  const [voiceText, setVoiceText] = useState(false);
  const [picker, setPicker] = useState(false);
  const [search, setSearch] = useState("");
  const row = useRef<HTMLDivElement>(null);
  const target = useRef<HTMLElement | null>(null);
  const press = useRef<{ timer: ReturnType<typeof setTimeout>; x: number; y: number } | null>(null);
  const longPressed = useRef(false);
  const unsent = isUnsent(message);
  const menuable = checked === undefined && !selectingText && (!summaryOnly || (!!summaryPart && summaryModel));
  useEffect(() => {
    if (!selectingText) return;
    const containsText = (node: EventTarget | Node | null) => {
      const element = node instanceof Element ? node : node instanceof Node ? node.parentElement : null;
      return !!element?.closest("[data-message-selectable]") && !!row.current?.contains(element);
    };
    const clearSelection = () => {
      const selection = document.getSelection();
      if (selection && containsText(selection.anchorNode)) selection.removeAllRanges();
    };
    const outside = (event: PointerEvent) => {
      if (!containsText(event.target)) onExitTextSelection();
    };
    const escape = (event: KeyboardEvent) => {
      if (event.key === "Escape") onExitTextSelection();
    };
    document.addEventListener("pointerdown", outside, true);
    document.addEventListener("keydown", escape);
    return () => {
      document.removeEventListener("pointerdown", outside, true);
      document.removeEventListener("keydown", escape);
      clearSelection();
    };
  }, [selectingText, onExitTextSelection]);
  function release() {
    if (press.current) clearTimeout(press.current.timer);
    press.current = null;
  }
  useEffect(() => release, []);
  function open() {
    if (!menuable || document.querySelector("dialog[open], .chat-action-layer")) return;
    target.current = row.current?.querySelector<HTMLElement>(".bubble, .sticker-message, .call-card") ?? row.current;
    setVoiceText(!!row.current?.querySelector(".cf-voice-message"));
    setPicker(false);
    setSearch("");
    setMenu(true);
  }
  const mine = message.reactions?.filter((reaction) => reaction.mine).map((reaction) => reaction.emoji) ?? [];
  const visible = !message.deleted && !message.expiry;
  const summarize = menu && summaryPart && summaryModel ? [{ id: "summarize" as const,
    label: summary.status === "done" || summaryShown || sharedSummary ? t("chats.actionSummarizeAgain") : t("chats.actionSummarize"),
    run: () => requestSummary(summaryPart), disabled: summary.status === "working" }] : [];
  const actions: { id: ActionIconName; label: string; run: () => void; danger?: boolean; disabled?: boolean }[] = !menu ? [] : summaryOnly ? summarize : [
    ...(visible ? [{ id: "reply" as const, label: t("chats.actionReply"), run: onReply }] : []),
    ...(message.text && visible ? [{ id: "copy" as const, label: t("common.copy"), run: onCopy }] : []),
    ...(canEdit(message) ? [{ id: "edit" as const, label: t("common.edit"), run: () => onDialog("edit") }] : []),
    ...(visible ? [{ id: message.pinnedAt ? "unpin" as const : "pin" as const, label: message.pinnedAt ? t("chats.actionUnpin") : t("chats.actionPin"), run: onPin }] : []),
    ...(canForward(message) ? [{ id: "forward" as const, label: t("chats.forward"), run: () => onDialog("forward") }] : []),
    { id: "delete", label: t("common.delete"), run: () => onDialog("delete"), danger: true },
    ...(onReport && canReport(message) ? [{ id: "report" as const, label: t("moderation.reportMessage"), run: onReport, danger: true }] : []),
    { id: "select-text", label: t("chats.actionSelectText"), run: onSelectText, disabled: !visible ||
      (!voiceText && (!message.text.trim() || !!message.sticker || !!message.callTranscript || !!message.callSummary)) },
    ...(onSpeak ? [{ id: "speak" as const, label: t("voice.speakMessage"), run: onSpeak }] : []),
    ...summarize,
    { id: "select", label: t("chats.actionSelectMessages"), run: onSelect },
  ];
  // A call card owns its timeline ID. Its summary menu can act on a transcript from a distant page.
  return <div ref={row} className="chat-message-row" data-message-id={summaryOnly ? undefined : message.id} data-own={message.authorId === "me"} data-checked={checked}
    data-playback-current={playing || undefined} aria-current={playing || undefined}
    data-menu-open={menu ? "" : undefined} data-selecting-text={selectingText || undefined}
    tabIndex={menuable ? 0 : undefined} aria-haspopup={menuable ? "dialog" : undefined}
    // i18n-ignore: key names, not text
    aria-keyshortcuts={menuable ? "Shift+F10 Enter" : undefined}
    onKeyDown={(event) => {
      if (event.target !== event.currentTarget) return;
      if (event.key === "ContextMenu" || (event.key === "F10" && event.shiftKey) || event.key === "Enter") {
        event.preventDefault();
        open();
      }
    }}
    onContextMenu={(event) => {
      if (!menuable || !(event.target as Element).closest(".chat-message-row") || !(event.currentTarget as HTMLElement).contains(event.target as Node)) return;
      event.preventDefault();
      release();
      if (event.nativeEvent instanceof PointerEvent && event.nativeEvent.pointerType === "touch") return;
      open();
    }}
    onPointerDown={(event) => {
      release();
      if (!event.isPrimary) return;
      longPressed.current = false;
      if ((event.target as Element).closest("dialog") || event.pointerType !== "touch" || !menuable) return;
      const { clientX: x, clientY: y } = event;
      press.current = { x, y, timer: setTimeout(() => {
        if (document.querySelector("dialog[open], .chat-action-layer")) return;
        longPressed.current = true;
        open();
      }, 440) };
    }}
    onTouchStart={(event) => { if (event.touches.length > 1) release(); }}
    onPointerMove={(event) => {
      if (press.current && Math.hypot(event.clientX - press.current.x, event.clientY - press.current.y) > 10) release();
    }}
    onPointerUp={release} onPointerCancel={release}
    onClickCapture={(event) => {
      release();
      if (longPressed.current) {
        longPressed.current = false;
        event.preventDefault();
        event.stopPropagation();
        return;
      }
      if ((event.target as Element).closest(".chat-action-layer, dialog")) return;
      if (checked !== undefined) {
        event.preventDefault();
        event.stopPropagation();
        onSelect();
      }
    }}>
    {checked !== undefined && <button type="button" role="checkbox" className="chat-message-check"
      aria-label={t("chats.a11ySelectMessage")} aria-checked={checked}><span aria-hidden="true">{checked ? "✓" : ""}</span></button>}
    {children}
    {!summaryOnly && !!message.reactions?.length && <div className="chat-reactions">
      {message.reactions.map(({ emoji, people, mine }) => <button key={emoji} type="button"
        aria-label={mine ? t("chats.a11yRemoveYourReaction", { emoji, count: people.length }) : t("chats.a11yReactionCount", { emoji, count: people.length })} aria-pressed={mine}
        onClick={() => mine ? onReact(emoji) : onDialog("reaction", emoji)}>{emoji} {people.length}</button>)}
    </div>}
    {menu && target.current && <FocusMenu label={t("chats.messageActions")} className="chat-message-menu" opener={row.current}
      messageAnchor={{ bubble: target.current, own: message.authorId === "me",
        media: !!message.media?.some(item => item.kind === "image" || item.kind === "video"),
        status: unsent ? row.current?.querySelector<HTMLElement>(".message-status") : null }}
      onClose={() => setMenu(false)}>
      {(close) => <>
        {!summaryOnly && !unsent && !message.deleted && <div className="focus-menu-reactions chat-quick-reactions" role="group" aria-label={t("chats.a11yReact")}>
          {reactions.map(([emoji, label]) => <button type="button" key={emoji} aria-label={t(label)} aria-pressed={mine.includes(emoji)}
            data-autofocus={emoji === reactions[0][0] || undefined} onClick={() => close(() => onReact(emoji))}>{emoji}</button>)}
          <button type="button" className="chat-more-emoji" aria-label={t("chats.a11yMoreEmoji")} aria-expanded={picker} onClick={() => setPicker(!picker)}>+</button>
        </div>}
        {picker && <div className="chat-emoji-search">
          <label>{t("chats.searchEmoji")} <input value={search} onChange={(event) => setSearch(event.target.value)} /></label>
          <div className="chat-reaction-picker">
            {searchEmoji(search).slice(0, 100).map(({ char, name }) => <button key={char} type="button" aria-label={name} aria-pressed={mine.includes(char)}
              onClick={() => close(() => onReact(char))}>{char}</button>)}
          </div>
        </div>}
        <div className="focus-menu-list chat-menu-actions" aria-label={t("chats.a11yActions")} role="group">
          {actions.filter((action) => !unsent || action.id === "delete").map((action) => <button key={action.id} type="button" className="focus-menu-item" data-menu-item data-action={action.id}
            data-danger={action.danger || undefined} disabled={action.disabled} onClick={() => close(action.run)}>
            <ActionIcon name={action.id} /><span>{action.label}</span>
          </button>)}
        </div>
      </>}
    </FocusMenu>}
  </div>;
}

interface DialogProps {
  kind: Dialog;
  messages: Message[];
  emoji?: string;
  destinations: Conversation[];
  onClose: () => void;
  onConfirm: (value: string | string[]) => Promise<void>;
}

export function ChatMessageDialog({ kind, messages, emoji, destinations, onClose, onConfirm }: DialogProps) {
  const [value, setValue] = useState(kind === "edit" ? messages[0]?.text ?? "" : "");
  const [sendTo, setSendTo] = useState<string[]>([]);
  useLanguage();
  const [failure, setFailure] = useState("");
  const [busy, setBusy] = useState(false);
  const title = t(({ edit: "chats.editMessage", forward: "chats.forwardMessages", delete: "chats.deleteMessages", clear: "chats.clearChat", reaction: "chats.reactions" } as const)[kind]);
  const reaction = messages[0]?.reactions?.find((item) => item.emoji === emoji);
  async function submit(value: string | string[]) {
    setBusy(true);
    setFailure("");
    try { await onConfirm(value); }
    catch (error) { setFailure(error instanceof Error ? error.message : t("chats.messagesUpdateError")); }
    finally { setBusy(false); }
  }
  return <Modal aria-label={title} className="chat-message-dialog" onClose={busy ? () => {} : onClose}>
    <h2>{title}</h2>
    {kind === "edit" && <form onSubmit={(event) => { event.preventDefault(); void submit(value.trim()); }}>
      <textarea aria-label={t("chats.editMessage")} value={value} onChange={(event) => setValue(event.target.value)} />
      <button className="button" disabled={busy || !value.trim() || value === messages[0]?.text}>{t("chats.saveEdit")}</button>
    </form>}
    {kind === "forward" && <>
      <input type="search" aria-label={t("chats.searchChats")} placeholder={t("chats.searchChats")} value={value} onChange={(event) => setValue(event.target.value)} />
      <div className="chat-forward-destinations">
        {destinations.filter(({ title }) => title.toLocaleLowerCase().includes(value.trim().toLocaleLowerCase())).map(({ id, title }) =>
          <label key={id}><input type="checkbox" checked={sendTo.includes(id)} onChange={(event) => setSendTo(event.target.checked ? [...sendTo, id] : sendTo.filter((value) => value !== id))} />{title}</label>)}
      </div>
      <button type="button" className="button" disabled={busy || !sendTo.length || !messages.every(canForward)} onClick={() => void submit(sendTo)}>{t("chats.forward")}</button>
    </>}
    {kind === "delete" && <div className="chat-action-buttons">
      <button type="button" className="button outline" disabled={busy} onClick={() => void submit("me")}>{messages.every(isUnsent) ? t("chats.deleteUnsent") : t("chats.deleteForMe")}</button>
      {messages.every(canDelete) && <button type="button" className="button outline" disabled={busy} onClick={() => void submit("everyone")}>{t("chats.deleteForEveryone")}</button>}
    </div>}
    {kind === "clear" && <>
      <p>{t("chats.clearConfirm")}</p>
      <button type="button" className="button outline danger" disabled={busy} onClick={() => void submit("clear")}>{t("chats.clearForEveryone")}</button>
    </>}
    {kind === "reaction" && <>
      <ul>{reaction?.people.map(({ id, name }) => <li key={id}>{reaction.emoji} {id === "me" || id === demo.me.id ? t("chats.you") : name}</li>)}</ul>
      {reaction?.mine && <button type="button" className="button outline" onClick={() => void submit(emoji!)}>{t("chats.removeMyReaction")}</button>}
    </>}
    {failure && <p role="alert">{failure}</p>}
    <button type="button" className="button outline" disabled={busy} onClick={onClose}>{kind === "reaction" ? t("common.close") : t("common.cancel")}</button>
  </Modal>;
}

export function MediaExpiryTile({ message, onOpen, onExpire }: { message: Message; onOpen?: () => void; onExpire?: () => void }) {
  const expiry = message.expiry!;
  const [now, setNow] = useState(() => Date.now());
  const expires = expiry.ends_at;
  const expired = expiry.status === "expired" || (expires != null && now >= expires);
  const done = useRef(false);
  useEffect(() => {
    if (expires == null || expired) return;
    const job = setInterval(() => setNow(Date.now()), 250);
    return () => clearInterval(job);
  }, [expires, expired]);
  useEffect(() => {
    if (expired && !done.current) { done.current = true; onExpire?.(); }
  }, [expired, onExpire]);
  const once = expiry.policy.kind === "once";
  const icon = <span aria-hidden="true">{once ? "🔥" : "◷"}</span>;
  if (expired) return <p className="chat-media-expiry">{icon} {once ? t("chats.mediaViewed") : t("chats.mediaExpired")}</p>;
  if (expiry.status === "opened") return <p className="chat-media-expiry" role="timer">{icon} {mediaClock(Math.ceil(((expires ?? now) - now) / 1000))}</p>;
  const blur = message.media?.[0]?.blur;
  return <button type="button" className="chat-disappearing-media" disabled={expiry.status === "sent"} onClick={onOpen}>
    {blur && <img src={blur} alt="" />}
    <strong>{icon} {once ? t("chats.viewOnce") : t("chats.timedMedia")}</strong>
  </button>;
}

export default ChatMessageActions;
