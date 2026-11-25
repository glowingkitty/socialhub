import { useId, useMemo, useState } from "react";
import QRCode from "qrcode";
import { appendFixtureMessage, recentFixtureChats } from "#lib/fixture-messages";
import { demo, personById, saveDemo } from "#lib/demo";
import { avatarSrc } from "#lib/media";
import { REAL_BACKEND } from "#lib/backend/mode";
import { shortPostLink } from "#lib/post-share-route";
import Icon from "./Icon";
import "./PostShare.css";

interface Props {
  postId: string;
}

export default function PostShare({ postId }: Props) {
  const heading = useId();
  const url = shortPostLink(postId);
  const qr = useMemo(() => QRCode.create(url, { errorCorrectionLevel: "M" }).modules, [url]);
  const dimension = qr.size + 8;
  const path = useMemo(() => Array.from(qr.data, (filled, index) => filled
    ? `M${index % qr.size + 4} ${Math.floor(index / qr.size) + 4}h1v1h-1z` : "").join(""), [qr]);
  const [selected, setSelected] = useState<string[]>([]);
  const [copyStatus, setCopyStatus] = useState("");
  const [sent, setSent] = useState("");
  const chats = REAL_BACKEND ? [] : recentFixtureChats(demo.conversations);
  const recipients = chats.filter((chat) => selected.includes(chat.id));
  const shareData = { url };
  const canShare = typeof navigator.share === "function" && (navigator.canShare?.(shareData) ?? true);

  async function copy() {
    try {
      await navigator.clipboard.writeText(url);
      setCopyStatus("Copied");
    } catch {
      setCopyStatus("Couldn’t copy. Select the link to copy it.");
    }
  }

  function send() {
    if (!recipients.length) return;
    const sentAt = new Date();
    for (const chat of recipients) appendFixtureMessage(chat, url, undefined, sentAt);
    saveDemo();
    setSent(`Sent to ${new Intl.ListFormat(undefined, { type: "conjunction" }).format(recipients.map((chat) => chat.title))}.`);
    setSelected([]);
  }

  return (
    <section className="post-share" aria-labelledby={heading} data-component="PostShare">
      <h3 id={heading}>Share post</h3>
      <div className="post-share-link">
        <input aria-label="Post link" value={url} readOnly onFocus={(event) => event.currentTarget.select()} />
        <button type="button" onClick={copy}>{copyStatus === "Copied" ? "Copied" : "Copy"}</button>
        {canShare && <button type="button" onClick={() => {
          void navigator.share(shareData).catch((error: DOMException) => {
            if (error.name !== "AbortError") setCopyStatus("Couldn’t open sharing. You can copy the link.");
          });
        }}>Share via…</button>}
      </div>
      <span className={copyStatus === "Copied" ? "sr-only" : "post-share-status"} role="status">{copyStatus}</span>
      <svg className="post-share-qr" role="img" aria-label="QR code for this post" viewBox={`0 0 ${dimension} ${dimension}`} shapeRendering="crispEdges">
        <rect width={dimension} height={dimension} fill="#fff" />
        <path d={path} fill="#000" />
      </svg>
      {chats.length > 0 && <>
        <h4>Recent contacts and groups</h4>
        <div className="post-share-recipients" role="group" aria-label="Recent contacts and groups">
          {chats.map((chat) => {
            const group = chat.personIds.length > 1;
            const checked = selected.includes(chat.id);
            return (
              <button type="button" key={chat.id} data-chat-id={chat.id} data-group={group || undefined}
                aria-pressed={checked} aria-label={group ? `${chat.title}, group` : chat.title}
                onClick={() => {
                  setSent("");
                  setSelected((ids) => checked ? ids.filter((id) => id !== chat.id) : [...ids, chat.id]);
                }}>
                <span className="post-share-avatar">
                  {group ? <Icon name="people" width={26} height={26} /> : <img src={avatarSrc(personById(chat.personIds[0]))} alt="" />}
                  {checked && <b aria-hidden="true">✓</b>}
                </span>
                <span>{chat.title}</span>
              </button>
            );
          })}
        </div>
        <div className="post-share-send">
          <span role="status">{sent}</span>
          <button type="button" disabled={!recipients.length} onClick={send}>Send</button>
        </div>
      </>}
    </section>
  );
}
