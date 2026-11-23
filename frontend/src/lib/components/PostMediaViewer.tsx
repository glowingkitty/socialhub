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
import "./PostMediaViewer.css";
import type { Post } from "#lib/types";
import { personById, saveDemo } from "#lib/demo";
import Icon from "./Icon";
import PostComments from "./PostComments";
import { avatarSrc, pictureSrc, videoOff, videoPlaceholder } from "#lib/media";
interface Props {
  post: Post & {
    video?: string;
    mediaLayout?: "landscape" | "portrait";
  };
  onAuthor: (id: string) => void;
  onClose: () => void;
}
export default function PostMediaViewer(props: Props) {
  useStore();
  const { post, onClose, onAuthor } = props;
  let author = personById(post.authorId);
  const shape = post.mediaLayout === "portrait" ? "portrait" : "landscape";
  // Media-off mode: a video post shows its placeholder; no <video> and no playback controls.
  const video = post.video && !videoOff(post.video) ? post.video : undefined;
  let commentsOpenRef = useLocalValue(false),
    mutedRef = useLocalValue(true),
    playingRef = useLocalValue(false),
    playErrorRef = useLocalValue(""),
    videoRef = useLocalValue<HTMLVideoElement | undefined>(undefined);
  useEffect(() => {
    mutedRef.current =
      localStorage.getItem("socialhub-video-muted") !== "false";
  }, []);
  function like() {
    post.liked = !post.liked;
    post.likes += post.liked ? 1 : -1;
    saveDemo();
  }
  function toggleMute() {
    mutedRef.current = !mutedRef.current;
    localStorage.setItem("socialhub-video-muted", String(mutedRef.current));
  }
  async function togglePlayback() {
    if (!videoRef.current) return;
    if (!videoRef.current.paused) {
      videoRef.current.pause();
      return;
    }
    try {
      await videoRef.current.play();
      playErrorRef.current = "";
    } catch {
      playErrorRef.current =
        "This video could not be played. Please try again.";
    }
  }
  const touch = useLocalValue({ y: 0 });
  return (
    <>
      <Modal
        aria-label={"Fullscreen post media"}
        onClose={onClose}
        onTouchStart={(e) => (touch.current.y = e.changedTouches[0].clientY)}
        onTouchEnd={(e) => {
          if (
            Math.abs(e.changedTouches[0].clientY - touch.current.y) > 120 &&
            !commentsOpenRef.current
          )
            onClose();
        }}
        className={["media-viewer"].filter(Boolean).join(" ")}
        data-component="PostMediaViewer"
      >
        <div
          className={[
            "stage",
            post.mediaLayout === "portrait" ? "portrait" : "",
          ]
            .filter(Boolean)
            .join(" ")}
          data-component="PostMediaViewer"
        >
          {post.video && !video ? (
            <img
              src={videoPlaceholder(`post/${post.id}`, shape)}
              alt={post.imageAlt || "Post video"}
              data-media-placeholder="video"
              data-component="PostMediaViewer"
            />
          ) : video ? (
            <>
              <video
                ref={(element) => {
                  videoRef.current = element!;
                }}
                src={video}
                poster={post.image}
                playsInline={true}
                muted={mutedRef.current}
                controls={true}
                preload={"metadata"}
                onPlay={() => (playingRef.current = true)}
                onPause={() => (playingRef.current = false)}
                onEnded={() => (playingRef.current = false)}
                aria-label={post.imageAlt || "Post video"}
                data-component="PostMediaViewer"
              ></video>
            </>
          ) : (
            <>
              {" "}
              <img
                src={pictureSrc(`post/${post.id}`, post.image!, shape)}
                alt={post.imageAlt || "Photo shared with the post"}
                data-component="PostMediaViewer"
              />
            </>
          )}
        </div>
        <button
          aria-label={"Close fullscreen media"}
          onClick={onClose}
          className={["viewer-close"].filter(Boolean).join(" ")}
          data-component="PostMediaViewer"
        >
          ×
        </button>
        {video ? (
          <>
            <button
              aria-label={playingRef.current ? "Pause video" : "Play video"}
              onClick={togglePlayback}
              className={["playback"].filter(Boolean).join(" ")}
              data-component="PostMediaViewer"
            >
              {playingRef.current ? "Ⅱ" : "▶"}
            </button>
            <button
              aria-label={mutedRef.current ? "Unmute video" : "Mute video"}
              aria-pressed={!mutedRef.current}
              onClick={toggleMute}
              className={["sound"].filter(Boolean).join(" ")}
              data-component="PostMediaViewer"
            >
              {mutedRef.current ? "Sound off" : "Sound on"}
            </button>
          </>
        ) : null}
        {playErrorRef.current ? (
          <>
            <p
              role={"status"}
              className={["play-error"].filter(Boolean).join(" ")}
              data-component="PostMediaViewer"
            >
              {playErrorRef.current}
            </p>
          </>
        ) : null}
        <aside
          className={["media-actions"].filter(Boolean).join(" ")}
          data-component="PostMediaViewer"
        >
          <button
            aria-label={post.liked ? "Unlike post" : "Like post"}
            aria-pressed={post.liked}
            onClick={like}
            className={[post.liked ? "liked" : ""].filter(Boolean).join(" ")}
            data-component="PostMediaViewer"
          >
            <Icon name={"heart"}></Icon>
            <small data-component="PostMediaViewer">{post.likes}</small>
          </button>
          <button
            aria-label={"Show comments"}
            aria-expanded={commentsOpenRef.current}
            onClick={() => (commentsOpenRef.current = !commentsOpenRef.current)}
            data-component="PostMediaViewer"
          >
            <Icon name={"comment"}></Icon>
            <small data-component="PostMediaViewer">
              {post.comments.length}
            </small>
          </button>
        </aside>
        {post.ai ? (
          <>
            <span
              title={"This image was generated with AI"}
              className={["ai-badge"].filter(Boolean).join(" ")}
              data-component="PostMediaViewer"
            >
              <Icon name={"ai"}></Icon>
              <span
                className={["sr-only"].filter(Boolean).join(" ")}
                data-component="PostMediaViewer"
              >
                AI generated
              </span>
            </span>
          </>
        ) : null}
        <footer data-component="PostMediaViewer">
          <button
            onClick={() => {
              onClose();
              onAuthor(author.id);
            }}
            className={["author"].filter(Boolean).join(" ")}
            data-component="PostMediaViewer"
          >
            <img
              src={avatarSrc(author)}
              alt={""}
              width={47}
              height={47}
              className={["avatar"].filter(Boolean).join(" ")}
              data-component="PostMediaViewer"
            />
            <span data-component="PostMediaViewer">
              <strong data-component="PostMediaViewer">{author.name}</strong>
              <small data-component="PostMediaViewer">
                {post.time} ·{" "}
                {post.audience === "met" ? "People you have met" : "Public"}
              </small>
            </span>
          </button>
          <span
            className={["comment-total"].filter(Boolean).join(" ")}
            data-component="PostMediaViewer"
          >
            {post.comments.length} comments
          </span>
        </footer>
        {commentsOpenRef.current ? (
          <>
            <section
              className={["comment-drawer"].filter(Boolean).join(" ")}
              data-component="PostMediaViewer"
            >
              <button
                aria-label={"Close comments"}
                onClick={() => (commentsOpenRef.current = false)}
                className={["drawer-close"].filter(Boolean).join(" ")}
                data-component="PostMediaViewer"
              >
                ×
              </button>
              <PostComments post={post}></PostComments>
            </section>
          </>
        ) : null}
      </Modal>
    </>
  );
}
