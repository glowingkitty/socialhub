import { useEffect } from "react";
import { dismissSharedVisit, sharedVisit, startSharedVisit } from "#lib/shared-visit";
import { useStore } from "#lib/store";
import PostCard from "./PostCard";

/** The post opened by share link, pinned at the top of the Posts feed for this visit. */
export default function SharedVisitPost() {
  useStore();
  useEffect(() => { startSharedVisit(); }, []);
  const { phase, post, author } = sharedVisit;
  if (phase === "none") return null;
  if (phase === "loading") return <p className="shared-visit-note" role="status">Opening the shared post…</p>;
  if (phase === "expired") return (
    <section className="shared-visit-expired" aria-labelledby="shared-expired" data-shared-visit>
      <h2 id="shared-expired">This link doesn’t work anymore</h2>
      <p>The person who shared it may have stopped sharing, or the link was cut off. Ask them for a new link.</p>
      <button type="button" className="text-button" onClick={dismissSharedVisit}>Dismiss</button>
    </section>
  );
  if (!post || !author) return null;
  return (
    <div className="sc-postspage post-entry shared-visit-post" data-shared-visit data-post-id={post.id}
      data-post-highlight={sharedVisit.highlight || undefined}>
      <p className="latest-own-label" data-shared-note>Shared with you via link</p>
      <PostCard post={post} author={author} sharedLink onAuthor={() => {}} />
    </div>
  );
}
