import { useEffect, useId, useMemo, useState } from "react";
import QRCode from "qrcode";
import { demo, personById } from "#lib/demo";
import { useGuestAccount } from "#lib/backend/guest";
import { shareRecipients } from "#lib/share-recipients";
import ShareRecipients from "./ShareRecipients";
import ShareActions from "./ShareActions";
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
  publicVisitor?: boolean;
}

/** Links made in this session, by post (opening Share again shows the same link, no new token). */
const sessionLinks = new Map<string, string>();
export function forgetSessionLink(postId: string) {
  sessionLinks.delete(postId);
}
export default function PostShare({ post, own, publicVisitor }: Props) {
  const heading = useId();
  const encrypted = post.audience !== "public";
  const [link, setLink] = useState<string>(encrypted ? sessionLinks.get(post.id) ?? "" : shortPostLink(post.id));
  const [failed, setFailed] = useState(false);
  const [warning, setWarning] = useState(false);
  const [creating, setCreating] = useState(false);
  const [stopping, setStopping] = useState(false);
  const [copyStatus, setCopyStatus] = useState("");
  const guest = useGuestAccount();
  const chats = guest || publicVisitor ? [] : shareRecipients(demo.conversations, demo.people,
    post.audience, personById(post.authorId), own);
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
      {!encrypted && !guest && !publicVisitor && <ShareActions link={shortPostLink(post.id)} />}
      {chats.length ? <ShareRecipients chats={chats} link={shortPostLink(post.id)} />
        : !own && post.audience === "met" ? <p className="post-share-note">Only people you and the author have both met can receive this post in chat. No eligible recent chats are available.</p>
        : !canLink ? <p className="post-share-note">Only the author can share a link to this post.</p> : null}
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
    <div className="post-share-link-and-qr">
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
    </div>
  );
}
