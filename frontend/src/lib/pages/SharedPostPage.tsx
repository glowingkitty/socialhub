import { useEffect, useState } from "react";
import PostCard from "#lib/components/PostCard";
import { sharedLink } from "#lib/share-link";
import { openSharedPost, type SharedPost } from "#lib/shared-post";
import "./SharedPostPage.css";

/**
 * A post opened by share link (`/s/<token>`; the key came in the fragment and is already gone
 * from the address bar). Read-only and without an account: the post is shown plainly, with no
 * audience, likes, comments or actions, and a gentle invitation to join.
 */
export default function SharedPostPage() {
  const [state, setState] = useState<{ phase: "loading" } | { phase: "ready"; shared: SharedPost } | { phase: "expired" }>({ phase: "loading" });
  useEffect(() => {
    const link = sharedLink();
    let cancelled = false;
    document.title = "Shared post · SocialHub";
    if (!link) {
      setState({ phase: "expired" });
      return;
    }
    void openSharedPost(link.token, link.key)
      .catch(() => null)
      .then((shared) => {
        if (!cancelled) setState(shared ? { phase: "ready", shared } : { phase: "expired" });
      });
    return () => { cancelled = true; };
  }, []);
  return (
    <main className="shared-post-page" data-component="SharedPostPage">
      <header className="shared-post-head">
        <a className="shared-post-brand" href="/" rel="noreferrer">SocialHub</a>
      </header>
      {state.phase === "loading" ? (
        <p className="shared-post-note" role="status">Opening the post…</p>
      ) : state.phase === "expired" ? (
        <section className="shared-post-expired" aria-labelledby="shared-expired">
          <h1 id="shared-expired">This link doesn’t work anymore</h1>
          <p>The person who shared it may have stopped sharing, or the link was cut off. Ask them for a new link.</p>
        </section>
      ) : (
        <>
          <p className="shared-post-note" data-shared-note>Shared with you via link</p>
          <PostCard post={state.shared.post} author={state.shared.author} sharedLink onAuthor={() => {}} />
        </>
      )}
      <aside className="shared-post-invite" aria-labelledby="shared-invite">
        <h2 id="shared-invite">Stay close to the people you meet</h2>
        <p>SocialHub keeps posts for the people you’ve met end-to-end encrypted.</p>
        <a className="button primary" href="/" rel="noreferrer">Join SocialHub</a>
      </aside>
    </main>
  );
}
