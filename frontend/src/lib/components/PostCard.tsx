import {
  Fragment,
  useEffect,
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
  function like() {
    post.liked = !post.liked;
    post.likes += post.liked ? 1 : -1;
    saveDemo();
  }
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
              src={author.avatar}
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
                    post.audience === "met" ? "People you have met" : "Public"
                  }
                  className={["audience"].filter(Boolean).join(" ")}
                  data-component="PostCard"
                >
                  {post.audience === "met" ? "● Met" : "◎ Public"}
                </span>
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
              {post.video ? (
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
                    src={post.image}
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
            className={["icon-action", post.liked ? "liked" : ""]
              .filter(Boolean)
              .join(" ")}
            data-component="PostCard"
          >
            <Icon name={"heart"}></Icon>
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
            <span data-component="PostCard">by</span>
            <span
              className={["commenters"].filter(Boolean).join(" ")}
              data-component="PostCard"
            >
              {post.comments.slice(0, 3).map((c, index) => (
                <Fragment key={index}>
                  <img
                    src={
                      (c.author === demo.me.name ||
                      c.author === demo.me.name.split(" ")[0]
                        ? demo.me
                        : personById(c.author.toLowerCase().split(" ")[0])
                      ).avatar
                    }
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
        {commentsOpenRef.current ? (
          <>
            <PostComments post={post}></PostComments>
          </>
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
