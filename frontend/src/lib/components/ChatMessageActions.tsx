import { useEffect, useRef, useState, type ReactNode } from "react";
import Modal from "#lib/Modal";
import FocusMenu from "./FocusMenu";
import { demo, personById } from "#lib/demo";
import { searchEmoji } from "#lib/emoji";
import { mediaClock } from "#lib/chat-media";
import type { Conversation, Message } from "#lib/types";
import "./ChatMessageActions.css";

const reactions = [
  ["❤️", "Heart"], ["👍", "Thumbs up"], ["😂", "Laugh"], ["😮", "Wow"], ["😢", "Sad"],
];
export const isUnsent = (message: Message) => !!message.upload && message.upload.phase !== "sent";

const canEdit = (message: Message) => message.canEdit ?? (message.authorId === "me" && !message.media?.length && !message.sticker && !message.deleted && !!message.sentAt && Date.now() - Date.parse(message.sentAt) < 86_400_000);
const canDelete = (message: Message) => !isUnsent(message) && (message.canDelete ?? (message.authorId === "me" && !message.deleted && !!message.sentAt && Date.now() - Date.parse(message.sentAt) < 86_400_000));
const canForward = (message: Message) => !isUnsent(message) && !message.expiry && !message.deleted;
const author = (message: Message) => message.authorId === "me" ? "You" : personById(message.authorId).name;

export function Quote({ message, prefix = "", onClick }: { message?: Message; prefix?: string; onClick: () => void }) {
  const visual = message?.media?.find((item) => item.blur && !message.expiry);
  return <button type="button" className="chat-quote" onClick={onClick} disabled={!message}>
    {visual?.blur && <img src={visual.blur} alt="" />}
    <span><strong>{message ? prefix + author(message) : "Original message unavailable"}</strong>
      {message && <small>{message.text.split("\n")[0] || (message.media?.length ? "Media" : "Message")}</small>}
    </span>
  </button>;
}

type Dialog = "edit" | "forward" | "delete" | "clear" | "reaction";
interface WrapperProps {
  message: Message;
  checked?: boolean;
  onSelect: () => void;
  onReply: () => void;
  onCopy: () => void;
  onPin: () => void;
  /** Picking your current emoji removes it; another one replaces it (one reaction per person). */
  onReact: (emoji: string) => void;
  onDialog: (kind: Exclude<Dialog, "clear">, emoji?: string) => void;
  children: ReactNode;
}

const icon = (path: ReactNode) => <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{path}</svg>;
const icons = {
  reply: icon(<><path d="M9 7 4 12l5 5" /><path d="M4 12h10a6 6 0 0 1 6 6v1" /></>),
  copy: icon(<><rect x="8" y="8" width="12" height="12" rx="2.5" /><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2" /></>),
  edit: icon(<><path d="M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16v4Z" /><path d="m13.5 6.5 4 4" /></>),
  pin: icon(<><path d="M9 4h6l-1 6 4 3v2H6v-2l4-3-1-6Z" /><path d="M12 15v5" /></>),
  forward: icon(<><path d="M15 7l5 5-5 5" /><path d="M20 12H10a6 6 0 0 0-6 6v1" /></>),
  delete: icon(<><path d="M4 7h16" /><path d="M9 7V4.5h6V7" /><path d="M6 7l1 13h10l1-13" /><path d="M10 11v5M14 11v5" /></>),
  select: icon(<><circle cx="12" cy="12" r="8.5" /><path d="m8.5 12 2.5 2.5 4.5-5" /></>),
};

/**
 * A message row. Long press (touch), right click or Shift+F10 / the context-menu key / Enter on
 * the focused message open its menu: the reaction bar, then one action per line with an icon
 * (owner feedback, 3 Dec 2026). There is no ••• button. Your own reaction chip removes your
 * reaction in one tap; other chips list who reacted.
 */
export function ChatMessageActions({ message, checked, onSelect, onReply, onCopy, onPin, onReact, onDialog, children }: WrapperProps) {
  const [menu, setMenu] = useState(false);
  const [picker, setPicker] = useState(false);
  const [search, setSearch] = useState("");
  const row = useRef<HTMLDivElement>(null);
  const target = useRef<HTMLElement | null>(null);
  const press = useRef<{ timer: ReturnType<typeof setTimeout>; x: number; y: number } | null>(null);
  const longPressed = useRef(false);
  const unsent = isUnsent(message);
  const menuable = checked === undefined;
  function release() {
    if (press.current) clearTimeout(press.current.timer);
    press.current = null;
  }
  useEffect(() => release, []);
  function open() {
    if (!menuable || document.querySelector("dialog[open], .chat-action-layer")) return;
    target.current = row.current?.querySelector<HTMLElement>(".bubble, .sticker-message") ?? row.current;
    setPicker(false);
    setSearch("");
    setMenu(true);
  }
  const mine = message.reactions?.filter((reaction) => reaction.mine).map((reaction) => reaction.emoji) ?? [];
  const visible = !message.deleted && !message.expiry;
  const actions: { id: keyof typeof icons; label: string; run: () => void; danger?: boolean }[] = [
    ...(visible ? [{ id: "reply" as const, label: "Reply", run: onReply }] : []),
    ...(message.text && visible ? [{ id: "copy" as const, label: "Copy", run: onCopy }] : []),
    ...(canEdit(message) ? [{ id: "edit" as const, label: "Edit", run: () => onDialog("edit") }] : []),
    ...(visible ? [{ id: "pin" as const, label: message.pinnedAt ? "Unpin" : "Pin", run: onPin }] : []),
    ...(canForward(message) ? [{ id: "forward" as const, label: "Forward", run: () => onDialog("forward") }] : []),
    { id: "delete", label: "Delete", run: () => onDialog("delete"), danger: true },
    { id: "select", label: "Select", run: onSelect },
  ];
  return <div ref={row} className="chat-message-row" data-message-id={message.id} data-own={message.authorId === "me"} data-checked={checked}
    data-menu-open={menu ? "" : undefined}
    tabIndex={menuable ? 0 : undefined} aria-haspopup={menuable ? "dialog" : undefined}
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
      if ((event.target as Element).closest("dialog") || event.pointerType === "mouse" || !menuable) return;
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
    {checked !== undefined && <button type="button" className="chat-message-check" aria-label="Select message" aria-pressed={checked}>{checked ? "✓" : "○"}</button>}
    {children}
    {!!message.reactions?.length && <div className="chat-reactions">
      {message.reactions.map(({ emoji, people, mine }) => <button key={emoji} type="button"
        aria-label={mine ? `Remove your ${emoji} reaction (${people.length})` : `${emoji} ${people.length} reactions`} aria-pressed={mine}
        onClick={() => mine ? onReact(emoji) : onDialog("reaction", emoji)}>{emoji} {people.length}</button>)}
    </div>}
    {menu && target.current && <FocusMenu label="Message actions" className="chat-message-menu" opener={row.current}
      messageAnchor={{ bubble: target.current, own: message.authorId === "me",
        media: !!message.media?.some(item => item.kind === "image" || item.kind === "video"),
        status: unsent ? row.current?.querySelector<HTMLElement>(".message-status") : null }}
      onClose={() => setMenu(false)}>
      {(close) => <>
        {!unsent && !message.deleted && <div className="focus-menu-reactions chat-quick-reactions" role="group" aria-label="React">
          {reactions.map(([emoji, label]) => <button type="button" key={emoji} aria-label={label} aria-pressed={mine.includes(emoji)}
            data-autofocus={emoji === reactions[0][0] || undefined} onClick={() => close(() => onReact(emoji))}>{emoji}</button>)}
          <button type="button" className="chat-more-emoji" aria-label="Choose another emoji" aria-expanded={picker} onClick={() => setPicker(!picker)}>+</button>
        </div>}
        {picker && <div className="chat-emoji-search">
          <label>Search emoji <input value={search} onChange={(event) => setSearch(event.target.value)} /></label>
          <div className="chat-reaction-picker">
            {searchEmoji(search).slice(0, 100).map(({ char, name }) => <button key={char} type="button" aria-label={name} aria-pressed={mine.includes(char)}
              onClick={() => close(() => onReact(char))}>{char}</button>)}
          </div>
        </div>}
        <div className="focus-menu-list chat-menu-actions" aria-label="Actions" role="group">
          {actions.filter((action) => !unsent || action.id === "delete").map((action) => <button key={action.id} type="button" className="focus-menu-item" data-menu-item data-action={action.id}
            data-danger={action.danger || undefined} onClick={() => close(action.run)}>
            {icons[action.id]}<span>{action.label}</span>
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
  const [failure, setFailure] = useState("");
  const [busy, setBusy] = useState(false);
  const title = { edit: "Edit message", forward: "Forward messages", delete: "Delete messages", clear: "Clear chat", reaction: "Reactions" }[kind];
  const reaction = messages[0]?.reactions?.find((item) => item.emoji === emoji);
  async function submit(value: string | string[]) {
    setBusy(true);
    setFailure("");
    try { await onConfirm(value); }
    catch (error) { setFailure(error instanceof Error ? error.message : "Couldn’t update the messages."); }
    finally { setBusy(false); }
  }
  return <Modal aria-label={title} className="chat-message-dialog" onClose={busy ? () => {} : onClose}>
    <h2>{title}</h2>
    {kind === "edit" && <form onSubmit={(event) => { event.preventDefault(); void submit(value.trim()); }}>
      <textarea aria-label="Edit message" value={value} onChange={(event) => setValue(event.target.value)} />
      <button className="button" disabled={busy || !value.trim() || value === messages[0]?.text}>Save edit</button>
    </form>}
    {kind === "forward" && <>
      <input type="search" aria-label="Search chats" placeholder="Search chats" value={value} onChange={(event) => setValue(event.target.value)} />
      <div className="chat-forward-destinations">
        {destinations.filter(({ title }) => title.toLocaleLowerCase().includes(value.trim().toLocaleLowerCase())).map(({ id, title }) =>
          <label key={id}><input type="checkbox" checked={sendTo.includes(id)} onChange={(event) => setSendTo(event.target.checked ? [...sendTo, id] : sendTo.filter((value) => value !== id))} />{title}</label>)}
      </div>
      <button type="button" className="button" disabled={busy || !sendTo.length || !messages.every(canForward)} onClick={() => void submit(sendTo)}>Forward</button>
    </>}
    {kind === "delete" && <div className="chat-action-buttons">
      <button type="button" className="button outline" disabled={busy} onClick={() => void submit("me")}>{messages.every(isUnsent) ? "Delete unsent message" : "Delete for me"}</button>
      {messages.every(canDelete) && <button type="button" className="button outline" disabled={busy} onClick={() => void submit("everyone")}>Delete for everyone</button>}
    </div>}
    {kind === "clear" && <>
      <p>Clear this chat for everyone? Messages will be deleted on all devices of everyone in this chat.</p>
      <button type="button" className="button outline danger" disabled={busy} onClick={() => void submit("clear")}>Clear for everyone</button>
    </>}
    {kind === "reaction" && <>
      <ul>{reaction?.people.map(({ id, name }) => <li key={id}>{reaction.emoji} {id === "me" || id === demo.me.id ? "You" : name}</li>)}</ul>
      {reaction?.mine && <button type="button" className="button outline" onClick={() => void submit(emoji!)}>Remove my reaction</button>}
    </>}
    {failure && <p role="alert">{failure}</p>}
    <button type="button" className="button outline" disabled={busy} onClick={onClose}>{kind === "reaction" ? "Close" : "Cancel"}</button>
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
  if (expired) return <p className="chat-media-expiry">{icon} {once ? "Viewed" : "Media expired"}</p>;
  if (expiry.status === "opened") return <p className="chat-media-expiry" role="timer">{icon} {mediaClock(Math.ceil(((expires ?? now) - now) / 1000))}</p>;
  const blur = message.media?.[0]?.blur;
  return <button type="button" className="chat-disappearing-media" disabled={expiry.status === "sent"} onClick={onOpen}>
    {blur && <img src={blur} alt="" />}
    <strong>{icon} {once ? "View once" : "Timed media"}</strong>
  </button>;
}

export default ChatMessageActions;
