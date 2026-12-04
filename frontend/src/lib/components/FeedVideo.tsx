import { useEffect, useRef, useState } from "react";
import { loadFullMedia, postMedia } from "#lib/demo-post-store";
import type { Post } from "#lib/types";

let current: HTMLVideoElement | undefined;

/** The visible card plays silently. Its poster stays visible while the video starts. */
export default function FeedVideo({ post, enabled }: { post: Post; enabled: boolean }) {
  const box = useRef<HTMLSpanElement>(null);
  const player = useRef<HTMLVideoElement>(null);
  const [visible, setVisible] = useState(false);
  const [playing, setPlaying] = useState(false);
  const source = postMedia(post)[0]?.source || post.video;

  useEffect(() => {
    const node = box.current;
    const reducedData = (navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData;
    if (!node || !enabled || reducedData) {
      setVisible(false);
      return;
    }
    let inView = false;
    const update = () => setVisible(inView && document.visibilityState === "visible");
    const observer = new IntersectionObserver(([entry]) => {
      inView = !!entry?.isIntersecting;
      update();
    }, { rootMargin: "-18% 0px -24% 0px", threshold: 0 });
    observer.observe(node);
    document.addEventListener("visibilitychange", update);
    return () => {
      observer.disconnect();
      document.removeEventListener("visibilitychange", update);
    };
  }, [enabled]);

  useEffect(() => {
    if (!visible || source) return;
    const timer = window.setTimeout(() => { void loadFullMedia(post.id); }, 180);
    return () => clearTimeout(timer);
  }, [visible, source, post.id]);

  useEffect(() => {
    const video = player.current;
    if (!visible || !source || !video) return;
    current?.pause();
    current = video;
    void video.play().catch(() => undefined);
    return () => {
      video.pause();
      if (current === video) current = undefined;
    };
  }, [visible, source]);

  return <span ref={box} className="feed-video" aria-hidden="true">
    {visible && source ? <video ref={player} src={source} muted playsInline loop preload="none"
      onPlaying={() => setPlaying(true)} onPause={() => setPlaying(false)} className={playing ? "playing" : ""} /> : null}
  </span>;
}
