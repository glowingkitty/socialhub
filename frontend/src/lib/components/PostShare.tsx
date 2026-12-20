import { useEffect, useState } from "react";
import { demo, personById } from "#lib/demo";
import { useGuestAccount } from "#lib/backend/guest";
import { shareRecipients } from "#lib/share-recipients";
import ShareSheet, { useShortLink } from "./ShareSheet";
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
  onClose: () => void;
}

/** Links made in this session, by post (opening Share again shows the same link, no new token). */
const sessionLinks = new Map<string, string>();
export function forgetSessionLink(postId: string) {
  sessionLinks.delete(postId);
}
export default function PostShare({ post, own, publicVisitor, onClose }: Props) {
  const encrypted = post.audience !== "public";
  // A public post shares by its short link; the long `/p/<id>` link still works and is what chats carry.
  const short = useShortLink(encrypted ? undefined : "post", post.id);
  const [encryptedLink, setLink] = useState<string>(encrypted ? sessionLinks.get(post.id) ?? "" : "");
  const link = encrypted ? encryptedLink : short.url ?? (short.failed ? shortPostLink(post.id) : "");
  const [failed, setFailed] = useState(false);
  const [warning, setWarning] = useState(false);
  const [creating, setCreating] = useState(false);
  const [stopping, setStopping] = useState(false);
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

  const metNote = !own && post.audience === "met" ? t("posts.shareMetNote") : !canLink ? t("posts.shareAuthorOnly") : undefined;
  return (
    <ShareSheet heading={t("posts.sharePost")} onClose={onClose} linkLabel={t("posts.a11yPostLink")} qrLabel={t("posts.a11yQr")}
      url={canLink && link ? link : undefined} pending={canLink && !encrypted && !link}
      recipientLink={shortPostLink(post.id)} chats={chats} shared={postSnapshot(post, own ? demo.me : personById(post.authorId))}
      postActions={!encrypted && !guest && !publicVisitor} note={chats.length ? undefined : metNote}>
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
      {stopping ? <StopSharingDialog post={post} onClose={() => setStopping(false)} onStopped={() => { sessionLinks.delete(post.id); setLink(""); }} /> : null}
    </ShareSheet>
  );
}
