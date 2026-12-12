import Modal from "#lib/Modal";
import { useEffect, useId, useMemo, useState } from "react";
import QRCode from "qrcode";
import { demo, personById } from "#lib/demo";
import { useGuestAccount } from "#lib/backend/guest";
import { shareRecipients } from "#lib/share-recipients";
import ShareRecipients from "./ShareRecipients";
import ShareActions from "./ShareActions";
import { backend } from "#lib/backend";
import { shortPostLink } from "#lib/post-share-route";
import { postSnapshot } from "#lib/shared-items";
import { rememberShareLinkWarning, shareLinkWarned } from "#lib/share-link";
import type { Post } from "#lib/types";
import Icon from "./Icon";
import { StopSharingDialog } from "./PostCard";
import "./PostShare.css";
import { t, tRich } from "#lib/i18n";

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
      setCopyStatus("copied");
    } catch {
      setCopyStatus(t("posts.copyError"));
    }
  }

  return (
    <section className="post-share" aria-labelledby={heading} data-component="PostShare" data-encrypted={encrypted || undefined}>
      <h3 id={heading}>{t("posts.sharePost")}</h3>
      {canLink && link ? <ShareLink url={link} copyStatus={copyStatus} onCopy={copy} onShareError={() => setCopyStatus(t("posts.shareOpenError"))} /> : null}
      {canLink && encrypted && !link ? (
        <div className="post-share-create" role="status">
          {failed ? <>
            <p>{t("posts.linkError")}</p>
            <button type="button" className="button" onClick={() => void create()}>{t("common.retry")}</button>
          </> : creating ? <p>{t("posts.makingLink")}</p> : (
            <button type="button" className="button primary" onClick={() => void create()}>
              <Icon name="share" width={16} height={16} /> {t("posts.makeLink")}
            </button>
          )}
        </div>
      ) : null}
      {warning && link ? (
        <div className="post-share-warning" role="note" data-share-warning>
          <p>{tRich("posts.linkWarning", { strong: (chunks) => <strong>{chunks}</strong> })}</p>
          <div className="post-share-warning-actions">
            <button type="button" className="button" onClick={() => { rememberShareLinkWarning(); setWarning(false); }}>{t("posts.gotIt")}</button>
          </div>
        </div>
      ) : null}
      {own && encrypted && (post.sharedByLink || link) ? (
        <p className="post-share-active" data-share-active>
          <span>{t("posts.sharedByLinkActive")}</span>
          <button type="button" className="button" onClick={() => setStopping(true)}>{t("posts.stopSharing")}</button>
        </p>
      ) : null}
      {!encrypted && !guest && !publicVisitor && <ShareActions link={shortPostLink(post.id)} />}
      {chats.length ? <ShareRecipients chats={chats} link={shortPostLink(post.id)} shared={postSnapshot(post, own ? demo.me : personById(post.authorId))} />
        : !own && post.audience === "met" ? <p className="post-share-note">{t("posts.shareMetNote")}</p>
        : !canLink ? <p className="post-share-note">{t("posts.shareAuthorOnly")}</p> : null}
      {stopping ? <StopSharingDialog post={post} onClose={() => setStopping(false)} onStopped={() => { sessionLinks.delete(post.id); setLink(""); }} /> : null}
    </section>
  );
}

function ShareLink({ url, copyStatus, onCopy, onShareError }: { url: string; copyStatus: string; onCopy: () => void; onShareError: () => void }) {
  const [expanded, setExpanded] = useState(false);
  const qr = useMemo(() => QRCode.create(url, { errorCorrectionLevel: "M" }).modules, [url]);
  const dimension = qr.size + 8;
  const path = useMemo(() => Array.from(qr.data, (filled, index) => filled
    ? `M${index % qr.size + 4} ${Math.floor(index / qr.size) + 4}h1v1h-1z` : "").join(""), [qr]);
  const code = (<svg aria-hidden="true" viewBox={`0 0 ${dimension} ${dimension}`} shapeRendering="crispEdges">
        <rect width={dimension} height={dimension} fill="#fff" />
        <path d={path} fill="#000" />
      </svg>);
  const shareData = { url };
  const canShare = typeof navigator.share === "function" && (navigator.canShare?.(shareData) ?? true);
  return (
    <div className="post-share-link-and-qr">
      <div className="post-share-link">
        <input aria-label={t("posts.a11yPostLink")} value={url} readOnly onFocus={(event) => event.currentTarget.select()} />
        <button type="button" onClick={onCopy}>{t(copyStatus === "copied" ? "posts.copied" : "posts.copy")}</button>
        {canShare && <button type="button" onClick={() => {
          void navigator.share(shareData).catch((error: DOMException) => {
            if (error.name !== "AbortError") onShareError();
          });
        }}>{t("posts.shareVia")}</button>}
      </div>
      <span className={copyStatus === "copied" ? "sr-only" : "post-share-status"} role="status">{copyStatus === "copied" ? t("posts.copied") : copyStatus}</span>
      <button type="button" className="post-share-qr" aria-label={t("posts.a11yQr")} aria-haspopup="dialog"
        onClick={() => setExpanded(true)}>{code}</button>
      {expanded && <Modal className="post-qr-fullscreen" aria-label={t("posts.a11yQr")} onClose={() => setExpanded(false)}>
        <button type="button" aria-label={t("common.close")} onClick={() => setExpanded(false)}>{code}</button>
      </Modal>}
    </div>
  );
}
