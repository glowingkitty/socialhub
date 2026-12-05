/**
 * The full-screen profile picture viewer (owner, 3 Dec 2026): tapping the profile picture (own
 * profile or a contact) opens the picture over the whole window with the controls laid over it,
 * and the circle grows into the picture (shared-element transition): the picture starts where
 * the portrait is, cropped to its circle, and grows into the whole fitted picture while the dark
 * background fades in; closing shrinks it back into the circle. Reduced motion, a portrait
 * that is off screen or no picture: a quick fade.
 *
 * Used by ProfileMediaSheet (own profile pictures) and ContactMediaViewer (a contact's picture).
 * The portrait element is supplied as the animation origin.
 * The picture is the element marked `data-avatar-image` inside the viewer.
 * Apple: FullscreenProfilePicture in ContactMediaViewer.swift.
 */
import { useLayoutEffect, useRef, useState, type ComponentProps, type ReactNode } from "react";
import Modal from "#lib/Modal";
import { AiLabel } from "./MediaBadges";
import { easeInOut, fadeDuration, pageDuration, reducedMotion } from "#lib/motion";
import "./AvatarViewer.css";

interface Rect { left: number; top: number; width: number; height: number }

/**
 * Keyframes that move the full-window picture (object-fit: contain) from the circle `from` to its
 * fitted place: scaled down around the circle's centre and clipped to the centred square the
 * portrait shows (object-fit: cover in a circle), rounded into a circle. `natural`: the picture's
 * own size (unknown: treated as square).
 */
export function avatarFlight(from: Rect, box: Rect, natural: { width: number; height: number }): Keyframe[] {
  const fit = natural.width && natural.height ? Math.min(box.width / natural.width, box.height / natural.height) : 0;
  const width = fit ? natural.width * fit : Math.min(box.width, box.height);
  const height = fit ? natural.height * fit : Math.min(box.width, box.height);
  const side = Math.min(width, height);
  const scale = Math.min(from.width, from.height) / side;
  const dx = from.left + from.width / 2 - (box.left + box.width / 2);
  const dy = from.top + from.height / 2 - (box.top + box.height / 2);
  const round = (value: number) => Math.round(value * 100) / 100;
  return [
    {
      transform: `translate(${round(dx)}px, ${round(dy)}px) scale(${round(scale * 1000) / 1000})`,
      clipPath: `inset(${round((box.height - side) / 2)}px ${round((box.width - side) / 2)}px round ${round(side / 2)}px)`,
    },
    {
      transform: "translate(0px, 0px) scale(1)",
      clipPath: `inset(${round((box.height - height) / 2)}px ${round((box.width - width) / 2)}px round 0px)`,
    },
  ];
}

function visibleOrigin(origin?: HTMLElement | null): Rect | null {
  if (!origin?.isConnected) return null;
  const rect = origin.getBoundingClientRect();
  if (!rect.width || rect.bottom < 0 || rect.top > innerHeight || rect.right < 0 || rect.left > innerWidth) return null;
  return rect;
}

/** Waits up to 300 ms for the picture element to be rendered. */
async function pictureSoon(find: () => HTMLImageElement | null) {
  const until = performance.now() + 300;
  while (!find() && performance.now() < until) await new Promise((resolve) => requestAnimationFrame(resolve));
}

async function ready(image: HTMLImageElement | null) {
  if (!image || (image.complete && image.naturalWidth)) return;
  await Promise.race([image.decode().catch(() => {}), new Promise((resolve) => setTimeout(resolve, 250))]);
}

type Props = Omit<ComponentProps<"dialog">, "onClose" | "children"> & {
  /** Runs once the closing transition has finished. */
  onClose: () => void;
  origin?: HTMLElement | null;
  /** The controls laid over the picture's top edge (title, close, choices). */
  header: (close: () => void) => ReactNode;
  children: ReactNode;
};

/**
 * "AI generated" on a full-screen profile picture or background (owner, 5 Dec 2026): the post
 * viewer's label (PostMediaViewer `.viewer-ai`, the same `AiLabel`), top right, level with Close.
 * Callers put it in their heading row just before Close. Never for a private picture (it can't be
 * AI generated); a private background can carry it.
 */
export function ViewerAiLabel() {
  return <AiLabel className="viewer-ai ai-badge" />;
}

export default function AvatarViewer({ onClose, origin, header, children, className, ...props }: Props) {
  const backdropRef = useRef<HTMLDivElement>(null);
  const closing = useRef(false);
  const transitionId = useRef(0);
  const [phase, setPhase] = useState<"opening" | "open" | "closing">("opening");

  function parts() {
    const node = backdropRef.current?.closest("dialog");
    return {
      node,
      image: node?.querySelector<HTMLImageElement>("img[data-avatar-image]") ?? null,
      backdrop: node?.querySelector<HTMLElement>(".av-backdrop") ?? null,
      chrome: [...(node?.querySelectorAll<HTMLElement>(".av-chrome") ?? [])],
    };
  }

  /** Plays the open (forward) or close (reverse) transition; resolves when it is done. */
  async function transition(forward: boolean) {
    const id = ++transitionId.current;
    // The picture may arrive a moment later (an older picture is cut to its crop first; the
    // content marks that with `data-avatar-pending`).
    if (forward && !parts().image && parts().node?.querySelector("[data-avatar-pending]")) await pictureSoon(() => parts().image);
    const { node, image, backdrop, chrome } = parts();
    const reduced = reducedMotion();
    const from = reduced ? null : visibleOrigin(origin);
    if (forward) await ready(image);
    if (!node?.isConnected || id !== transitionId.current) return;
    const flight = from && image && image.naturalWidth && Number(image.parentElement?.dataset.zoom ?? 1) <= 1
      ? avatarFlight(from, image.getBoundingClientRect(), { width: image.naturalWidth, height: image.naturalHeight })
      : null;
    const duration = flight ? pageDuration : reduced ? fadeDuration : pageDuration * 0.6;
    const timing = { duration, easing: easeInOut, fill: "both" as const, direction: forward ? "normal" as const : "reverse" as const };
    const animations: Animation[] = [];
    const hidden = flight && origin instanceof HTMLElement ? origin : null;
    // The portrait is "in flight": hidden in the header while the picture moves.
    if (hidden) hidden.style.visibility = "hidden";
    node.dataset.ready = "";
    if (backdrop) animations.push(backdrop.animate({ opacity: [0, 1] }, timing));
    for (const element of chrome) {
      animations.push(element.animate({ opacity: [0, 1] }, flight ? { ...timing, duration: duration * 0.6, delay: forward ? duration * 0.4 : 0 } : timing));
    }
    if (image) {
      animations.push(flight
        ? image.animate(flight, timing)
        : image.animate(reduced ? { opacity: [0, 1] } : { opacity: [0, 1], transform: ["scale(0.96)", "scale(1)"] }, timing));
    }
    await Promise.all(animations.map((animation) => animation.finished.catch(() => {})));
    if (id !== transitionId.current) return;
    if (hidden) hidden.style.visibility = "";
    if (forward) for (const animation of animations) animation.cancel();
  }

  useLayoutEffect(() => {
    let active = true;
    void transition(true).then(() => { if (active && !closing.current) setPhase("open"); });
    return () => {
      active = false;
      transitionId.current += 1;
      if (origin instanceof HTMLElement) origin.style.visibility = "";
    };
  }, []);

  function close() {
    if (closing.current) return;
    closing.current = true;
    setPhase("closing");
    for (const animation of parts().node?.getAnimations({ subtree: true }) ?? []) animation.cancel();
    void transition(false).then(onClose);
  }

  return (
    <Modal {...props} animateOpening={false} onClose={close}
      className={["avatar-viewer", className].filter(Boolean).join(" ")} data-transition={phase} data-component="AvatarViewer">
      <div ref={backdropRef} className="av-backdrop" aria-hidden="true" />
      <header className="av-chrome av-top">{header(close)}</header>
      {children}
    </Modal>
  );
}
