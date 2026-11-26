import { useGuestAccount } from "#lib/backend/guest";
import type { Post } from "#lib/types";
import PostCard from "./PostCard";
import Icon from "./Icon";

interface Props {
  post?: Post;
  backLabel?: string;
  onBack: () => void;
  onAuthor: (id: string) => void;
}

export default function PostDetail({ post, backLabel, onBack, onAuthor }: Props) {
  const guest = !!useGuestAccount();
  return (
    <div className="post-detail page-content narrow">
      <button className="back detail-back" type="button" aria-label={`Back to ${backLabel ?? "posts"}`} onClick={onBack}>
        <Icon name="memberBack" width={14} height={24} />
        {backLabel ?? "Posts"}
      </button>
      {guest && post ? <p className="guest-data-label">Dummy data</p> : null}
      {post ? <PostCard post={post} onAuthor={onAuthor} /> : <p className="empty">This post is unavailable.</p>}
    </div>
  );
}
