import Modal from "#lib/Modal";
import { crosspostResults } from "#lib/crosspost";
import { t } from "#lib/i18n";
import type { Post } from "#lib/types";
import AudienceIcon from "./AudienceIcon";
import CrosspostStatus, { CrosspostLinks, postPermalink } from "./CrosspostStatus";
import { AUDIENCE_CHOICES } from "./PostAudienceDialog";

export function hasExternalPosts(post: Post, own: boolean) {
  return post.audience === "public" && (
    !!post.crosspostLinks?.some(({ url }) => postPermalink(url)) ||
    (own && !!(crosspostResults[post.id] ?? post.crossposts)?.some(({ status }) => status === "sent"))
  );
}

export default function PostDetails({ post, own, onClose, onChange }: {
  post: Post;
  own: boolean;
  onClose: () => void;
  onChange?: () => void;
}) {
  const [, label, hint] = AUDIENCE_CHOICES.find(([kind]) => kind === post.audience)!;
  const rows = own ? crosspostResults[post.id] ?? post.crossposts : undefined;
  return <Modal className="report-dialog" aria-label={t("posts.details")} data-component="ReportDialog" onClose={onClose}>
    <h2>{t("posts.details")}</h2>
    <p><AudienceIcon kind={post.audience} external={hasExternalPosts(post, own)} /> <strong>{t(label)}</strong></p>
    <p>{t(hint)}</p>
    {rows?.length ? <CrosspostStatus postId={post.id} rows={rows} /> : null}
    {post.crosspostLinks?.length ? <CrosspostLinks links={post.crosspostLinks} /> : null}
    <div className="report-actions">
      <button type="button" className="button" onClick={onClose}>{t("common.close")}</button>
      {onChange && <button type="button" className="button primary" onClick={onChange}>{t("posts.changeAudience")}</button>}
    </div>
  </Modal>;
}
