import { useGuestAccount } from "#lib/backend/guest";
import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import { API_URL, REAL_BACKEND } from "#lib/backend/mode";
import { publicPhotoUrl, publicPostView, registerPublicPostMedia, type PublicPost } from "#lib/backend/public-posts";
import { me } from "#lib/fixtures";
import type { Person, Post } from "#lib/types";
import PostCard from "./PostCard";
import Icon from "./Icon";
import PaneClose from "./PaneClose";
import { t } from "#lib/i18n";

interface Props {
  post?: Post;
  id?: string;
  backLabel?: string;
  onBack: () => void;
  onAuthor: (id: string) => void;
}

export default function PostDetail({ post, id, backLabel, onBack, onAuthor }: Props) {
  const guest = !!useGuestAccount();
  const [remote, setRemote] = useState<{ post: Post | null; author?: Person }>();
  useEffect(() => {
    if (post || !id || !REAL_BACKEND) return;
    const controller = new AbortController();
    async function load() {
      if (!guest) return { post: await backend().posts.get?.(id!) ?? null };
      const response = await fetch(`${API_URL}/public/posts/${encodeURIComponent(id!)}`, { signal: controller.signal });
      if (!response.ok) return { post: null };
      const data = await response.json() as PublicPost;
      if (controller.signal.aborted) return { post: null };
      const authorId = data.author_id ?? data.username;
      registerPublicPostMedia(data);
      return { post: publicPostView(data, authorId), author: {
        ...me, id: authorId, name: data.username, handle: data.username,
        avatar: publicPhotoUrl(data.author_id, data.photo_version),
      } };
    }
    void load().then((result) => { if (!controller.signal.aborted) setRemote(result); })
      .catch(() => { if (!controller.signal.aborted) setRemote({ post: null }); });
    return () => controller.abort();
  }, [guest, id, !!post]);
  const shown = post ?? remote?.post;
  return (
    <div className="post-detail page-content narrow">
      <button className="back detail-back" type="button" aria-label={t("posts.a11yBackTo", { label: backLabel ?? t("posts.backPosts") })} onClick={onBack}>
        <PaneClose />
        <Icon name="memberBack" width={14} height={24} />
        {backLabel ?? t("posts.heading")}
      </button>
      {shown ? <PostCard post={shown} dummy={shown.dummy} guestPublic={!!remote?.author} author={remote?.author} onAuthor={onAuthor} />
        : <p className="empty" role="status">{t(REAL_BACKEND && id && !remote ? "posts.loadingPost" : "posts.postUnavailable")}</p>}
    </div>
  );
}
