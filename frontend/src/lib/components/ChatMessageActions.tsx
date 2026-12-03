import { useEffect, useRef, useState, type ReactNode } from "react";
import Modal from "#lib/Modal";
import { demo, personById } from "#lib/demo";
import { searchEmoji } from "#lib/emoji";
import { mediaClock } from "#lib/chat-media";
import type { Conversation, Message } from "#lib/types";
import "./ChatMessageActions.css";

const reactions = [
  ["❤️", "Heart"], ["👍", "Thumbs up"], ["😂", "Laugh"], ["😮", "Wow"], ["😢", "Sad"],
];
const canEdit = (message: Message) => message.canEdit ?? (message.authorId === "me" && !message.media?.length && !message.sticker && !message.deleted && !!message.sentAt && Date.now() - Date.parse(message.sentAt) < 86_400_000);
const canDelete = (message: Message) => message.canDelete ?? (message.authorId === "me" && !message.deleted && !!message.sentAt && Date.now() - Date.parse(message.sentAt) < 86_400_000);
const canForward = (message: Message) => !message.expiry && !message.deleted && !message.sticker?.own;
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
  onReact: (emoji: string) => void;
  onDialog: (kind: Exclude<Dialog, "clear">, emoji?: string) => void;
  children: ReactNode;
}

export function ChatMessageActions({ message, checked, onSelect, onReply, onCopy, onPin, onReact, onDialog, children }: WrapperProps) {
  const [menu, setMenu] = useState(false);
  const [picker, setPicker] = useState(false);
  const [search, setSearch] = useState("");
  const [inspecting, setInspecting] = useState("");
  const press = useRef<{ timer: ReturnType<typeof setTimeout>; x: number; y: number } | null>(null);
  const longPressed = useRef(false);
  function release() {
    if (press.current) clearTimeout(press.current.timer);
    press.current = null;
  }
  useEffect(() => release, []);
  function close() { setMenu(false); setPicker(false); setSearch(""); }
  function choose(action: () => void) { close(); action(); }
  return <div className="chat-message-row" data-message-id={message.id} data-own={message.authorId === "me"} data-checked={checked}
    onContextMenu={(event) => {
      if (checked !== undefined || message.upload) return;
      event.preventDefault();
      release();
      if (!document.querySelector("dialog[open]") && (!(event.nativeEvent instanceof PointerEvent) ||
          event.nativeEvent.pointerType !== "touch")) setMenu(true);
    }}
    onPointerDown={(event) => {
      release();
      if (!event.isPrimary) return;
      longPressed.current = false;
      if ((event.target as Element).closest("dialog") || event.pointerType === "mouse" ||
          checked !== undefined || message.upload) return;
      const { clientX: x, clientY: y } = event;
      press.current = { x, y, timer: setTimeout(() => {
        if (document.querySelector("dialog[open]")) return;
        longPressed.current = true;
        setMenu(true);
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
      } else if (checked !== undefined && !(event.target as Element).closest("dialog")) {
        event.preventDefault();
        event.stopPropagation();
        onSelect();
      }
    }}>
    {checked !== undefined && <button type="button" className="chat-message-check" aria-label="Select message" aria-pressed={checked}>{checked ? "✓" : "○"}</button>}
    {children}
    {checked === undefined && !message.upload && <button type="button" className="chat-message-more" aria-label="Message actions" onClick={() => setMenu(true)}>•••</button>}
    {!!message.reactions?.length && <div className="chat-reactions">
      {message.reactions.map(({ emoji, people, mine }) => <button key={emoji} type="button" aria-label={`${emoji} ${people.length} reactions`} aria-pressed={mine}
        onClick={() => {
          if (inspecting === emoji && mine) { setInspecting(""); onReact(emoji); }
          else { setInspecting(emoji); onDialog("reaction", emoji); }
        }}>{emoji} {people.length}</button>)}
    </div>}
    {menu && <Modal aria-label="Message actions" className="chat-message-dialog" onClose={close}>
      {!message.deleted && <div className="chat-quick-reactions" aria-label="React">
        {reactions.map(([emoji, label]) => <button className="button outline" type="button" key={emoji} aria-label={label} onClick={() => choose(() => onReact(emoji))}>{emoji}</button>)}
        <button type="button" className="button outline" aria-label="Choose another emoji" onClick={() => setPicker(!picker)}>+</button>
      </div>}
      {picker && <>
        <label>Search emoji <input value={search} onChange={(event) => setSearch(event.target.value)} /></label>
        <div className="chat-reaction-picker">
          {searchEmoji(search).slice(0, 100).map(({ char, name }) => <button key={char} type="button" className="button outline" aria-label={name} onClick={() => choose(() => onReact(char))}>{char}</button>)}
        </div>
      </>}
      <div className="chat-action-buttons">
        {!message.deleted && !message.expiry && <button type="button" className="button outline" onClick={() => choose(onReply)}>Reply</button>}
        {message.text && !message.expiry && !message.deleted && <button type="button" className="button outline" onClick={() => choose(onCopy)}>Copy</button>}
        {canEdit(message) && <button type="button" className="button outline" onClick={() => choose(() => onDialog("edit"))}>Edit</button>}
        {!message.deleted && !message.expiry && <button type="button" className="button outline" onClick={() => choose(onPin)}>{message.pinnedAt ? "Unpin" : "Pin"}</button>}
        {canForward(message) && <button type="button" className="button outline" onClick={() => choose(() => onDialog("forward"))}>Forward</button>}
        <button type="button" className="button outline" onClick={() => choose(() => onDialog("delete"))}>Delete</button>
        <button type="button" className="button outline" onClick={() => choose(onSelect)}>Select</button>
      </div>
    </Modal>}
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
      <button type="button" className="button outline" disabled={busy} onClick={() => void submit("me")}>Delete for me</button>
      {messages.every(canDelete) && <button type="button" className="button outline" disabled={busy} onClick={() => void submit("everyone")}>Delete for everyone</button>}
    </div>}
    {kind === "clear" && <>
      <p>Clear this chat for you on all your devices?</p>
      <button type="button" className="button outline" disabled={busy} onClick={() => void submit("clear")}>Clear chat</button>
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
