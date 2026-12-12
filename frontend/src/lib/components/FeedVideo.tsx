import { useEffect, useRef, useState } from "react";
import { loadFullMedia, postMedia } from "#lib/demo-post-store";
import type { Post } from "#lib/types";

let current: HTMLVideoElement | undefined;

/** The visible card plays silently. Its poster stays visible while the video starts. */
export default function FeedVideo({ post, enabled, voicePlaying }: { post: Post; enabled: boolean; voicePlaying?: boolean }) {
  const box = useRef<HTMLSpanElement>(null);
  const player = useRef<HTMLVideoElement>(null);
  const [nearby, setNearby] = useState(false);
  const [visible, setVisible] = useState(false);
  const [playing, setPlaying] = useState(false);
  const source = postMedia(post)[0]?.source || post.video;

  useEffect(() => {
    const node = box.current;
    const reducedData = (navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData;
    if (!node || !enabled || reducedData) {
      setNearby(false);
      setVisible(false);
      return;
    }
    let inView = false;
    let inPreloadRange = false;
    const update = () => {
      const active = document.visibilityState === "visible";
      setNearby(active && (inPreloadRange || inView));
      setVisible(active && inView);
    };
    const observer = new IntersectionObserver(([entry]) => {
      inView = !!entry?.isIntersecting;
      update();
    }, { rootMargin: "-18% 0px -24% 0px", threshold: 0 });
    const preloader = new IntersectionObserver(([entry]) => {
      inPreloadRange = !!entry?.isIntersecting;
      update();
    }, { rootMargin: "350px 0px", scrollMargin: "350px 0px", threshold: 0 });
    observer.observe(node);
    preloader.observe(node);
    document.addEventListener("visibilitychange", update);
    return () => {
      observer.disconnect();
      preloader.disconnect();
      document.removeEventListener("visibilitychange", update);
    };
  }, [enabled]);

  useEffect(() => {
    if (!nearby || source) return;
    const timer = window.setTimeout(() => { void loadFullMedia(post.id); }, 180);
    return () => clearTimeout(timer);
  }, [nearby, source, post.id]);

  useEffect(() => {
    const video = player.current;
    if (!enabled || !visible || !source || !video) return;
    current?.pause();
    current = video;
    void video.play().catch(() => undefined);
    return () => {
      video.pause();
      if (current === video) current = undefined;
    };
  }, [enabled, visible, source]);

  useEffect(() => {
    const video = player.current;
    if (!video) return;
    video.volume = 0.15;
    // Some mobile browsers ignore element volume. Keep the clip intelligible in that case.
    video.muted = !voicePlaying || video.volume > 0.16;
    if (voicePlaying && visible && video.paused) void video.play().catch(() => undefined);
  }, [voicePlaying, nearby, visible, source, enabled]);

  return <span ref={box} className="feed-video" aria-hidden="true">
    {enabled && nearby && source ? <video ref={player} src={source} muted playsInline loop preload="auto"
      onPlaying={() => setPlaying(true)} onPause={() => setPlaying(false)} className={playing ? "playing" : ""} /> : null}
  </span>;
}
