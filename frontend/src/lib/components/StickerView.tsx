import { useEffect, useRef, useState } from "react";
import "./StickerView.css";
import { reducedMotion } from "#lib/motion";
import { t } from "#lib/i18n";
import { playsVp9Alpha, readTgs, type StickerFormat } from "#lib/sticker-convert";
import type { StickerPart } from "#lib/sticker-library";

/** Where a sticker's parts come from: a library sticker, a received message, or plain URLs. */
export interface StickerSource {
  format: StickerFormat;
  hasStill: boolean;
  hasAnim: boolean;
  /** An object or file URL of one part. */
  url(part: StickerPart): Promise<string>;
}

interface Props {
  source: StickerSource;
  /** Accessible name; empty when a labelled button around it names it. */
  alt: string;
  /** Rendered size in CSS pixels (square). */
  size: number;
  /** Animate at all (the picker grid shows still frames for its many cells). */
  animate?: boolean;
}

function useReducedMotion() {
  const [reduced, setReduced] = useState(reducedMotion);
  useEffect(() => {
    const query = window.matchMedia("(prefers-reduced-motion: reduce)");
    const change = () => setReduced(query.matches);
    query.addEventListener("change", change);
    return () => query.removeEventListener("change", change);
  }, []);
  return reduced;
}
/** Whether the element is on screen; animations pause when it is not. */
function useVisible(node: HTMLElement | null) {
  const [visible, setVisible] = useState(false);
  useEffect(() => {
    if (!node || typeof IntersectionObserver === "undefined") {
      setVisible(true);
      return;
    }
    const observer = new IntersectionObserver(([entry]) => setVisible(entry.isIntersecting), { rootMargin: "64px" });
    observer.observe(node);
    return () => observer.disconnect();
  }, [node]);
  return visible;
}

type Plan = { kind: "img"; part: StickerPart } | { kind: "video" } | { kind: "lottie" } | { kind: "none" };
/**
 * What to draw: animated formats show their still (first frame) under reduced motion; video
 * stickers play as VP9 where alpha works, else their converted animated PNG, else the still.
 */
function plan(source: StickerSource, moving: boolean): Plan {
  const still: Plan = source.hasStill ? { kind: "img", part: "still" } : { kind: "none" };
  switch (source.format) {
    case "webp":
    case "png":
      return { kind: "img", part: "main" };
    case "gif":
    case "apng":
      return moving || !source.hasStill ? { kind: "img", part: "main" } : still;
    case "tgs":
      return moving || !source.hasStill ? { kind: "lottie" } : still;
    case "webm":
      if (!moving) return still.kind === "none" && source.hasAnim ? { kind: "img", part: "anim" } : still;
      if (playsVp9Alpha()) return { kind: "video" };
      return source.hasAnim ? { kind: "img", part: "anim" } : still;
  }
}

/**
 * One sticker in any of the library's formats: WebP/PNG/GIF/APNG images, Lottie (TGS) through
 * lottie-web and VP9 video. Animations loop muted, pause off screen and show their first frame
 * when the person prefers reduced motion.
 */
export default function StickerView({ source, alt, size, animate = true }: Props) {
  const [box, setBox] = useState<HTMLSpanElement | null>(null);
  const reduced = useReducedMotion();
  const visible = useVisible(box);
  const moving = animate && !reduced;
  const what = plan(source, moving);
  const [url, setUrl] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);
  const video = useRef<HTMLVideoElement>(null);
  const lottieBox = useRef<HTMLSpanElement>(null);
  const part = what.kind === "img" ? what.part : what.kind === "none" ? null : "main";

  useEffect(() => {
    if (!part || !visible) return;
    let live = true;
    source
      .url(part)
      .then((u) => live && setUrl(u))
      .catch(() => live && setFailed(true));
    return () => {
      live = false;
    };
  }, [source, part, visible]);

  useEffect(() => {
    const v = video.current;
    if (!v) return;
    if (visible && moving) void v.play().catch(() => {});
    else v.pause();
  }, [visible, moving, url]);

  const player = useRef<{ destroy(): void; play(): void; pause(): void; goToAndStop(v: number, frame: boolean): void } | null>(null);
  useEffect(() => {
    if (what.kind !== "lottie" || !url || !lottieBox.current) return;
    let live = true;
    const node = lottieBox.current;
    void (async () => {
      try {
        const bytes = new Uint8Array(await (await fetch(url)).arrayBuffer());
        const data = await readTgs(bytes);
        const { default: lottie } = await import("lottie-web/build/player/lottie_light");
        if (!live) return;
        player.current = lottie.loadAnimation({ container: node, renderer: "svg", loop: true, autoplay: false, animationData: data, rendererSettings: { preserveAspectRatio: "xMidYMid meet" } });
        player.current.goToAndStop(0, true);
        setLottieReady((n) => n + 1);
      } catch {
        if (live) setFailed(true);
      }
    })();
    return () => {
      live = false;
      player.current?.destroy();
      player.current = null;
    };
  }, [what.kind, url]);
  const [lottieReady, setLottieReady] = useState(0);
  useEffect(() => {
    const p = player.current;
    if (!p) return;
    if (visible && moving) p.play();
    else if (!moving) p.goToAndStop(0, true);
    else p.pause();
  }, [visible, moving, lottieReady]);

  const style = { width: size, height: size };
  const label = alt ? { role: "img", "aria-label": alt } : { "aria-hidden": true };
  return (
    <span ref={setBox} className="sticker-view" style={style} data-format={source.format} data-motion={moving ? "on" : "off"} data-failed={failed || undefined} {...label} data-component="StickerView">
      {failed || what.kind === "none" ? (
        <span className="sticker-missing" data-component="StickerView">{failed ? t("stickers.unavailable") : ""}</span>
      ) : !url ? null : what.kind === "img" ? (
        <img src={url} alt="" width={size} height={size} decoding="async" draggable={false} data-component="StickerView" />
      ) : what.kind === "video" ? (
        <video ref={video} src={url} width={size} height={size} muted loop playsInline autoPlay={moving} disablePictureInPicture data-component="StickerView" />
      ) : (
        <span ref={lottieBox} className="sticker-lottie" data-component="StickerView" />
      )}
    </span>
  );
}
