import { backend } from "#lib/backend";
import { useGuestAccount } from "#lib/backend/guest";
import { API_URL } from "#lib/backend/mode";
import { useEffect, useId, useState, type FormEvent } from "react";
import { useStore } from "#lib/store";
import { useLocalValue } from "./component-state";
import "./PostComments.css";
import type { Post } from "#lib/types";
import { demo, notify, saveDemo } from "#lib/demo";
import { FILLER_HINT } from "#lib/demo-filler";
import { DummyHint } from "./DummyLabel";

interface Props {
  post: Post;
  guestPublic?: boolean;
  /** Demo filler: its sample comments only, nothing loaded or sent. */
  dummy?: boolean;
}

export default function PostComments({ post, guestPublic, dummy = false }: Props) {
  useStore();
  const guestAccount = useGuestAccount();
  const inputId = useId();
  const replyRef = useLocalValue("");
  const [sending, setSending] = useState(false);
  const [publicReplies, setPublicReplies] = useState<Post["comments"] | null>(null);
  const [publicError, setPublicError] = useState(false);

  useEffect(() => {
    if (!guestAccount || !guestPublic) return;
    const controller = new AbortController();
    setPublicReplies(null);
    setPublicError(false);
    fetch(`${API_URL}/public/posts/${encodeURIComponent(post.id)}/replies`, { signal: controller.signal })
      .then(async (response) => {
        if (!response.ok) throw new Error("replies_unavailable");
        const { replies } = await response.json() as { replies: Post["comments"] };
        if (!controller.signal.aborted) setPublicReplies(replies);
      })
      .catch(() => { if (!controller.signal.aborted) setPublicError(true); });
    return () => controller.abort();
  }, [guestAccount, guestPublic, post.id]);

  useEffect(() => {
    const replies = backend().posts.replies;
    if (guestAccount || dummy || !replies) return;
    let active = true;
    void replies(post).then((comments) => {
      if (active) post.comments = comments;
    }, (error: Error) => { if (active) notify(error.message); });
    return () => { active = false; };
  }, [guestAccount, dummy, post]);

  function comment(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const text = replyRef.current.trim();
    if (guestAccount || dummy || !text || sending) return;
    const { reply, replies } = backend().posts;
    if (reply && replies) {
      setSending(true);
      void reply(post, text)
        .then(async () => {
          replyRef.current = "";
          post.comments = await replies(post);
        })
        .catch((error: Error) => notify(error.message))
        .finally(() => setSending(false));
      return;
    }
    post.comments.push({ id: crypto.randomUUID(), author: demo.me.name, text });
    replyRef.current = "";
    saveDemo();
  }

  const comments = guestPublic && guestAccount ? publicReplies : post.comments;
  return (
    <section aria-label="Comments" className="comments" data-component="PostComments">
      <h3 data-component="PostComments">Comments{comments ? ` · ${comments.length}` : ""}</h3>
      {comments?.map((reply) => (
        <p key={reply.id} data-component="PostComments">
          <strong data-component="PostComments">{reply.author}</strong>
          <span data-component="PostComments">{reply.text}</span>
        </p>
      ))}
      {!comments && <p role="status" className="muted" data-component="PostComments">
        {publicError ? "Comments couldn’t load." : "Loading comments…"}
      </p>}
      {comments?.length === 0 && <p className="muted" data-component="PostComments">
        {guestAccount ? "No comments yet." : "Start the conversation."}
      </p>}
      {guestAccount ? (
        <button type="button" className="text-button comment-signup" onClick={() => guestAccount("signup")}>
          Sign up to comment
        </button>
      ) : dummy ? (
        <DummyHint>{FILLER_HINT.post}</DummyHint>
      ) : (
        <form onSubmit={comment} data-component="PostComments">
          <label htmlFor={inputId} className="sr-only" data-component="PostComments">Add a comment</label>
          <input id={inputId} placeholder="Add a comment…" maxLength={1000} value={replyRef.current}
            onInput={(event) => { replyRef.current = event.currentTarget.value; }} data-component="PostComments" />
          <button disabled={sending || !replyRef.current.trim()} className="button primary" data-component="PostComments">
            Post
          </button>
        </form>
      )}
    </section>
  );
}
