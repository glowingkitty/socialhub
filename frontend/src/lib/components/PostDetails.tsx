import BottomSheet from "./BottomSheet";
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
  // A small bottom sheet, only as tall as its content (owner, 24 Dec 2026).
  return <BottomSheet className="post-details-sheet" heading={t("posts.details")} onClose={onClose}
    footer={onChange && <button type="button" className="button primary" onClick={onChange}>{t("posts.changeAudience")}</button>}>
    <p><AudienceIcon kind={post.audience} external={hasExternalPosts(post, own)} /> <strong>{t(label)}</strong></p>
    <p>{t(hint)}</p>
    {rows?.length ? <CrosspostStatus postId={post.id} rows={rows} /> : null}
    {post.crosspostLinks?.length ? <CrosspostLinks links={post.crosspostLinks} /> : null}
  </BottomSheet>;
}
