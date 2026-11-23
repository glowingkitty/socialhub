import { backend } from "#lib/backend";
import { notify } from "#lib/demo";
import {
  Fragment,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./PostCard.css";
import type { Post } from "#lib/types";
import { demo, personById, saveDemo } from "#lib/demo";
import Icon from "./Icon";
import PostComments from "./PostComments";
import PostMediaViewer from "./PostMediaViewer";
import { locationText } from "#lib/post-location";
import { easeInOut, reducedMotion } from "#lib/motion";
import { avatarSrc, picturePlaceholder, pictureSrc, videoOff } from "#lib/media";
interface Props {
  post: Post & {
    video?: string;
    mediaLayout?: "landscape" | "portrait";
  };
  onAuthor: (id: string) => void;
}
export default function PostCard(props: Props) {
  useStore();
  const { post, onAuthor } = props;
  let commentsOpenRef = useLocalValue(false),
    fullscreenRef = useLocalValue(false);
  let author = personById(post.authorId);
  let portrait = post.mediaLayout === "portrait";
  const heart = useRef<SVGSVGElement>(null);
  const burst = useRef<HTMLSpanElement>(null);
  const count = useRef<HTMLSpanElement>(null);
  const [liking, setLiking] = useState(false);
  function like() {
    const remote = backend().posts.like;
    if (remote) {
      if (liking) return;
      setLiking(true);
      void remote(post).catch((error: Error) => notify(error.message)).finally(() => setLiking(false));
      return;
    }
    post.liked = !post.liked;
    post.likes += post.liked ? 1 : -1;
    saveDemo();
    // Reduced motion: only the colour changes.
    if (reducedMotion()) return;
    count.current?.animate(
      { transform: [`translateY(${post.liked ? 7 : -7}px)`, "translateY(0)"], opacity: [0, 1] },
      { duration: 220, easing: easeInOut },
    );
    if (!post.liked) return;
    heart.current?.animate(
      [{ transform: "scale(1)" }, { transform: "scale(1.3)", offset: 0.4 }, { transform: "scale(0.94)", offset: 0.72 }, { transform: "scale(1)" }],
      { duration: 420, easing: "cubic-bezier(0.34, 1.56, 0.64, 1)" },
    );
    burst.current?.animate(
      { transform: ["scale(0.35)", "scale(1.7)"], opacity: [0.75, 0] },
      { duration: 460, easing: "cubic-bezier(0.22, 1, 0.36, 1)" },
    );
  }

  // Comments expand and collapse (grid rows 0fr ↔ 1fr, 300 ms ease-in-out); they stay
  // mounted while collapsing and unmount once closed.
  const commentsOpen = commentsOpenRef.current;
  const [commentsMounted, setCommentsMounted] = useState(commentsOpen);
  const revealRef = useRef<HTMLDivElement>(null);
  const [commentsExpanded, setCommentsExpanded] = useState(commentsOpen);
  useEffect(() => {
    if (commentsOpen) {
      setCommentsMounted(true);
      let frame = requestAnimationFrame(() => {
        frame = requestAnimationFrame(() => {
          // Make sure the closed (0fr) state has been computed before opening, so the
          // transition always runs (a busy page can skip the frame in between).
          revealRef.current?.getBoundingClientRect();
          setCommentsExpanded(true);
        });
      });
      return () => cancelAnimationFrame(frame);
    }
    setCommentsExpanded(false);
    const timer = window.setTimeout(() => setCommentsMounted(false), reducedMotion() ? 0 : 320);
    return () => clearTimeout(timer);
  }, [commentsOpen]);
  // Opening always animates from closed, even when the closed state never got a frame
  // of its own (a busy page, or the panel mounting already open).
  useLayoutEffect(() => {
    if (!commentsExpanded || reducedMotion()) return;
    revealRef.current?.animate({ gridTemplateRows: ["0fr", "1fr"] }, { duration: 300, easing: easeInOut });
  }, [commentsExpanded]);
  return (
    <>
      <article
        data-node-id={portrait ? "118:920" : "154:2350"}
        className={[
          "post-card",
          portrait ? "portrait" : "",
          !post.image && !post.video ? "text-only" : "",
        ]
          .filter(Boolean)
          .join(" ")}
        data-component="PostCard"
      >
        <header data-component="PostCard">
          <button
            onClick={() => onAuthor(author.id)}
            className={["author"].filter(Boolean).join(" ")}
            data-component="PostCard"
          >
            <img
              src={avatarSrc(author)}
              alt={""}
              width={47}
              height={47}
              className={["avatar"].filter(Boolean).join(" ")}
              data-component="PostCard"
            />
            <span data-component="PostCard">
              <strong data-component="PostCard">{author.name}</strong>
              <small data-component="PostCard">
                {post.time}{" "}
                <span
                  title={
                    post.audience === "close" ? "Close friends" : post.audience === "met" ? "People you have met" : "Public"
                  }
                  className={["audience"].filter(Boolean).join(" ")}
                  data-component="PostCard"
                >
                  {post.audience === "close" ? "● Close friends" : post.audience === "met" ? "● Met" : "◎ Public"}
                </span>
                {post.location ? (
                  <span className="post-location" title={`Shared from: ${locationText(post.location)}`} data-component="PostCard">
                    <svg width="10" height="12" viewBox="0 0 10 12" aria-hidden="true">
                      <path d="M5 0a5 5 0 0 0-5 5c0 3.6 5 7 5 7s5-3.4 5-7a5 5 0 0 0-5-5Zm0 7a2 2 0 1 1 0-4 2 2 0 0 1 0 4Z" fill="currentColor" />
                    </svg>
                    {locationText(post.location)}
                  </span>
                ) : null}
              </small>
            </span>
          </button>
        </header>
        <p
          className={["post-text"].filter(Boolean).join(" ")}
          data-component="PostCard"
        >
          {post.text}
        </p>
        {post.image || post.video ? (
          <>
            <button
              aria-label={
                post.video ? "Open video fullscreen" : "Open photo fullscreen"
              }
              onClick={() => (fullscreenRef.current = true)}
              className={["media-button"].filter(Boolean).join(" ")}
              data-component="PostCard"
            >
              {post.video && videoOff(post.video) ? (
                <>
                  {/* Media-off mode: the post's picture placeholder under the usual play symbol; no video loads. */}
                  <img
                    src={picturePlaceholder(`post/${post.id}`, portrait ? "portrait" : "landscape")}
                    alt={post.imageAlt || "Video shared with the post"}
                    data-media-placeholder="video"
                    className={["post-media"].filter(Boolean).join(" ")}
                    data-component="PostCard"
                  />
                  <span
                    aria-hidden={"true"}
                    className={["play-symbol"].filter(Boolean).join(" ")}
                    data-component="PostCard"
                  >
                    ▶
                  </span>
                </>
              ) : post.video ? (
                <>
                  <video
                    src={post.video}
                    poster={post.image}
                    muted={true}
                    playsInline={true}
                    preload={"metadata"}
                    aria-label={post.imageAlt || "Video shared with the post"}
                    className={["post-media"].filter(Boolean).join(" ")}
                    data-component="PostCard"
                  ></video>
                  <span
                    aria-hidden={"true"}
                    className={["play-symbol"].filter(Boolean).join(" ")}
                    data-component="PostCard"
                  >
                    ▶
                  </span>
                </>
              ) : (
                <>
                  {" "}
                  <img
                    src={pictureSrc(`post/${post.id}`, post.image!, portrait ? "portrait" : "landscape")}
                    alt={post.imageAlt || "Photo shared with the post"}
                    loading={"lazy"}
                    className={["post-media"].filter(Boolean).join(" ")}
                    data-component="PostCard"
                  />
                </>
              )}
              {post.ai ? (
                <>
                  <span
                    className={["media-ai"].filter(Boolean).join(" ")}
                    data-component="PostCard"
                  >
                    <Icon name={"ai"}></Icon>
                  </span>
                </>
              ) : null}
            </button>
          </>
        ) : null}
        {post.ai ? (
          <>
            <p
              className={["ai"].filter(Boolean).join(" ")}
              data-component="PostCard"
            >
              <Icon name={"ai"}></Icon>Image is AI generated{" "}
              <span
                title={"The author marked this image as generated with AI."}
                className={["info"].filter(Boolean).join(" ")}
                data-component="PostCard"
              >
                ?
              </span>
            </p>
          </>
        ) : null}
        <footer data-component="PostCard">
          <button
            aria-label={post.liked ? "Unlike post" : "Like post"}
            aria-pressed={post.liked}
            onClick={like}
            disabled={liking}
            className={["icon-action", post.liked ? "liked" : ""]
              .filter(Boolean)
              .join(" ")}
            data-component="PostCard"
          >
            <span className="heart-wrap" data-component="PostCard">
              <span ref={burst} className="like-burst" aria-hidden="true" data-component="PostCard" />
              <svg ref={heart} className="heart" width="24" height="22" viewBox="0 0 24 22" aria-hidden="true" data-component="PostCard">
                <path d="M12 20.3 10.6 19C5.4 14.4 2 11.3 2 7.5A5.4 5.4 0 0 1 7.5 2c1.7 0 3.4.8 4.5 2.1A6 6 0 0 1 16.5 2 5.4 5.4 0 0 1 22 7.5c0 3.8-3.4 6.9-8.6 11.5L12 20.3Z" />
              </svg>
            </span>
            <span ref={count} className="like-count" aria-hidden="true" data-component="PostCard">
              {post.likes}
            </span>
          </button>
          <button
            aria-label={`${post.likes} likes, ${post.comments.length} comments`}
            onClick={() => (commentsOpenRef.current = !commentsOpenRef.current)}
            className={["counts"].filter(Boolean).join(" ")}
            data-component="PostCard"
          >
            {post.comments.length}
            <span
              className={["mini-comment"].filter(Boolean).join(" ")}
              data-component="PostCard"
            >
              <Icon name={"miniComment"}></Icon>
            </span>
            {backend().mode === "fixtures" || post.comments.length > 0 ? <span data-component="PostCard">by</span> : null}
            <span
              className={["commenters"].filter(Boolean).join(" ")}
              data-component="PostCard"
            >
              {post.comments.slice(0, 3).map((c, index) => (
                <Fragment key={index}>
                  <img
                    src={avatarSrc(
                      c.author === demo.me.name ||
                      c.author === demo.me.name.split(" ")[0]
                        ? demo.me
                        : personById(c.author.toLowerCase().split(" ")[0]),
                    )}
                    alt={c.author}
                    width={20}
                    height={20}
                    data-component="PostCard"
                  />
                </Fragment>
              ))}
            </span>
            {post.comments.length > 3 ? (
              <>
                <span data-component="PostCard">
                  +{post.comments.length - 3}
                </span>
              </>
            ) : null}
          </button>
          <button
            aria-label={"Show comments"}
            aria-expanded={commentsOpenRef.current}
            onClick={() => (commentsOpenRef.current = !commentsOpenRef.current)}
            className={["icon-action"].filter(Boolean).join(" ")}
            data-component="PostCard"
          >
            <Icon name={"comment"}></Icon>
          </button>
        </footer>
        {commentsMounted ? (
          <div ref={revealRef} className="comments-reveal" data-open={commentsExpanded || undefined} data-component="PostCard">
            <div data-component="PostCard">
              <PostComments post={post}></PostComments>
            </div>
          </div>
        ) : null}
      </article>
      {fullscreenRef.current ? (
        <>
          <PostMediaViewer
            post={post}
            onAuthor={onAuthor}
            onClose={() => (fullscreenRef.current = false)}
          ></PostMediaViewer>
        </>
      ) : null}
    </>
  );
}
