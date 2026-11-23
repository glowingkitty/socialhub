import { backend } from "#lib/backend";
import {
  Fragment,
  useEffect,
  useId,
  useState,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./PostComments.css";
import type { Post } from "#lib/types";
import { demo, notify, saveDemo } from "#lib/demo";
interface Props {
  post: Post;
}
export default function PostComments(props: Props) {
  useStore();
  const { post } = props;
  const inputId = useId();
  let replyRef = useLocalValue("");
  const [sending, setSending] = useState(false);
  useEffect(() => {
    const replies = backend().posts.replies;
    if (!replies) return;
    let active = true;
    void replies(post).then((comments) => {
      if (active) post.comments = comments;
    }, (error: Error) => { if (active) notify(error.message); });
    return () => { active = false; };
  }, [post]);
  function comment(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const text = replyRef.current.trim();
    if (!text || sending) return;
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
    post.comments.push({
      id: crypto.randomUUID(),
      author: demo.me.name,
      text: replyRef.current.trim(),
    });
    replyRef.current = "";
    saveDemo();
  }
  return (
    <>
      <section
        aria-label={"Comments"}
        className={["comments"].filter(Boolean).join(" ")}
        data-component="PostComments"
      >
        <h3 data-component="PostComments">Comments · {post.comments.length}</h3>
        {post.comments.map((comment, index) => (
          <Fragment key={comment.id}>
            <p data-component="PostComments">
              <strong data-component="PostComments">{comment.author}</strong>
              <span data-component="PostComments">{comment.text}</span>
            </p>
          </Fragment>
        ))}
        {!post.comments.length ? (
          <>
            <p
              className={["muted"].filter(Boolean).join(" ")}
              data-component="PostComments"
            >
              Start the conversation.
            </p>
          </>
        ) : null}
        <form onSubmit={comment} data-component="PostComments">
          <label
            htmlFor={inputId}
            className={["sr-only"].filter(Boolean).join(" ")}
            data-component="PostComments"
          >
            Add a comment
          </label>
          <input
            id={inputId}
            placeholder={"Add a comment…"}
            maxLength={1000}
            value={replyRef.current}
            onInput={(event) => {
              replyRef.current = event.currentTarget.value;
            }}
            data-component="PostComments"
          />
          <button
            disabled={sending || !replyRef.current.trim()}
            className={["button primary"].filter(Boolean).join(" ")}
            data-component="PostComments"
          >
            Post
          </button>
        </form>
      </section>
    </>
  );
}
