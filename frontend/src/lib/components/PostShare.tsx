import { useEffect, useId, useMemo, useState } from "react";
import QRCode from "qrcode";
import { appendFixtureMessage, recentFixtureChats } from "#lib/fixture-messages";
import { demo, personById, saveDemo } from "#lib/demo";
import { avatarSrc } from "#lib/media";
import { REAL_BACKEND } from "#lib/backend/mode";
import { backend } from "#lib/backend";
import { shortPostLink } from "#lib/post-share-route";
import { rememberShareLinkWarning, shareLinkWarned } from "#lib/share-link";
import type { Post } from "#lib/types";
import Icon from "./Icon";
import { StopSharingDialog } from "./PostCard";
import "./PostShare.css";

interface Props {
  post: Post;
  /** The signed-in person wrote it (only the author can share a met or close-friends post by link). */
  own: boolean;
}

/**
 * Share a post in one tap (owner request, 29 Nov 2026). Public posts: the link, QR code and
 * recent chats for anyone. Met and close-friends posts: only the author; opening Share makes the
 * link at once (it carries the post's key in its fragment) and offers Stop sharing right there.
 * The one-time warning shows beside the link, never as a step before it.
 */
/** Links made in this session, by post (opening Share again shows the same link, no new token). */
const sessionLinks = new Map<string, string>();
export function forgetSessionLink(postId: string) {
  sessionLinks.delete(postId);
}
export default function PostShare({ post, own }: Props) {
  const heading = useId();
  const encrypted = post.audience !== "public";
  const [link, setLink] = useState<string>(encrypted ? sessionLinks.get(post.id) ?? "" : shortPostLink(post.id));
  const [failed, setFailed] = useState(false);
  const [warning, setWarning] = useState(false);
  const [creating, setCreating] = useState(false);
  const [stopping, setStopping] = useState(false);
  const [selected, setSelected] = useState<string[]>([]);
  const [copyStatus, setCopyStatus] = useState("");
  const [sent, setSent] = useState("");
  const chats = REAL_BACKEND ? [] : recentFixtureChats(demo.conversations);
  const recipients = chats.filter((chat) => selected.includes(chat.id));
  const canLink = !encrypted || own;

  async function create() {
    setCreating(true);
    setFailed(false);
    try {
      const url = await backend().posts.shareLink?.(post);
      if (url) {
        sessionLinks.set(post.id, url);
        setLink(url);
        if (!shareLinkWarned()) setWarning(true);
      }
    } catch {
      setFailed(true);
    } finally {
      setCreating(false);
    }
  }

  // One tap: the link (and its QR code) is made as soon as Share opens.
  useEffect(() => {
    if (canLink && encrypted && !link && backend().posts.shareLink) void create();
  }, []);

  async function copy() {
    try {
      await navigator.clipboard.writeText(link);
      setCopyStatus("Copied");
    } catch {
      setCopyStatus("Couldn’t copy. Select the link to copy it.");
    }
  }

  function send() {
    if (!recipients.length) return;
    const sentAt = new Date();
    // In-app chats get the post's address (no key): only people who can see the post open it.
    for (const chat of recipients) appendFixtureMessage(chat, shortPostLink(post.id), undefined, sentAt);
    saveDemo();
    setSent(`Sent to ${new Intl.ListFormat(undefined, { type: "conjunction" }).format(recipients.map((chat) => chat.title))}.`);
    setSelected([]);
  }

  return (
    <section className="post-share" aria-labelledby={heading} data-component="PostShare" data-encrypted={encrypted || undefined}>
      <h3 id={heading}>Share post</h3>
      {canLink && link ? <ShareLink url={link} copyStatus={copyStatus} onCopy={copy} onShareError={() => setCopyStatus("Couldn’t open sharing. You can copy the link.")} /> : null}
      {canLink && encrypted && !link ? (
        <div className="post-share-create" role="status">
          {failed ? <>
            <p>Couldn’t make a link. Check your connection and try again.</p>
            <button type="button" className="button" onClick={() => void create()}>Try again</button>
          </> : creating ? <p>Making a link…</p> : (
            <button type="button" className="button primary" onClick={() => void create()}>
              <Icon name="share" width={16} height={16} /> Make a new link
            </button>
          )}
        </div>
      ) : null}
      {warning && link ? (
        <div className="post-share-warning" role="note" data-share-warning>
          <p><strong>Anyone with the link can read this post</strong>, including whoever it’s forwarded to, until you stop sharing. They don’t need an account.</p>
          <div className="post-share-warning-actions">
            <button type="button" className="button" onClick={() => { rememberShareLinkWarning(); setWarning(false); }}>Got it</button>
          </div>
        </div>
      ) : null}
      {own && encrypted && (post.sharedByLink || link) ? (
        <p className="post-share-active" data-share-active>
          <span>Shared by link: anyone with it can read this post.</span>
          <button type="button" className="button" onClick={() => setStopping(true)}>Stop sharing</button>
        </p>
      ) : null}
      {!canLink ? <p className="post-share-note">Only the author can share a link to this post.</p> : null}
      {chats.length > 0 && <>
        <h4>Recent contacts and groups</h4>
        <div className="post-share-recipients" role="group" aria-label="Recent contacts and groups">
          {chats.map((chat) => {
            const group = !!chat.group || chat.personIds.length > 1;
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
      {stopping ? <StopSharingDialog post={post} onClose={() => setStopping(false)} onStopped={() => { sessionLinks.delete(post.id); setLink(""); }} /> : null}
    </section>
  );
}

function ShareLink({ url, copyStatus, onCopy, onShareError }: { url: string; copyStatus: string; onCopy: () => void; onShareError: () => void }) {
  const qr = useMemo(() => QRCode.create(url, { errorCorrectionLevel: "M" }).modules, [url]);
  const dimension = qr.size + 8;
  const path = useMemo(() => Array.from(qr.data, (filled, index) => filled
    ? `M${index % qr.size + 4} ${Math.floor(index / qr.size) + 4}h1v1h-1z` : "").join(""), [qr]);
  const shareData = { url };
  const canShare = typeof navigator.share === "function" && (navigator.canShare?.(shareData) ?? true);
  return (
    <>
      <div className="post-share-link">
        <input aria-label="Post link" value={url} readOnly onFocus={(event) => event.currentTarget.select()} />
        <button type="button" onClick={onCopy}>{copyStatus === "Copied" ? "Copied" : "Copy"}</button>
        {canShare && <button type="button" onClick={() => {
          void navigator.share(shareData).catch((error: DOMException) => {
            if (error.name !== "AbortError") onShareError();
          });
        }}>Share via…</button>}
      </div>
      <span className={copyStatus === "Copied" ? "sr-only" : "post-share-status"} role="status">{copyStatus}</span>
      <svg className="post-share-qr" role="img" aria-label="QR code for this post" viewBox={`0 0 ${dimension} ${dimension}`} shapeRendering="crispEdges">
        <rect width={dimension} height={dimension} fill="#fff" />
        <path d={path} fill="#000" />
      </svg>
    </>
  );
}
