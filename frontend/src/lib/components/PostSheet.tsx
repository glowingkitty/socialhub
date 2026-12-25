/**
 * A post (or the posts at one map spot) over the map (owner request, 29 Nov 2026): tapping a pin on
 * the Posts map or a profile map opens this sheet instead of scrolling to the post. Phones get a
 * bottom sheet, wide screens a centred card; it is always fully in view, the map stays where it
 * was behind it, and nothing inside scrolls on its own (only when the post is taller than the
 * screen does the whole sheet scroll as one). Close (top right), Esc and swipe down close it;
 * focus moves into the sheet and back to the pin afterwards. Native: PostSheet.swift.
 */
import { useEffect, useRef, type ReactNode } from "react";
import Modal from "#lib/Modal";
import { reducedMotion } from "#lib/motion";
import "./PostSheet.css";
import { REFINED } from "#lib/refined";
import Lucide from "./Lucide";
import { t } from "#lib/i18n";

/** How far a downward swipe must travel (or how fast) before it closes the sheet. */
const CLOSE_DISTANCE = 90;
const CLOSE_VELOCITY = 0.6; // px per ms

/** The control last activated (a map pin, a button): where focus returns when the sheet closes.
 *  Maps may move focus to themselves on the tap, so document.activeElement is not enough. */
let lastActivated: Element | null = null;
if (typeof document !== "undefined") {
  document.addEventListener("click", (event) => {
    lastActivated = (event.target as Element | null)?.closest?.('button, a, [role="button"]') ?? lastActivated;
  }, true);
}

export default function PostSheet({ label, closeLabel = t("posts.closePost"), onClose, onNext, children }: {
  label: string;
  closeLabel?: string;
  onClose: () => void;
  onNext?: () => void;
  children: ReactNode;
}) {
  const head = useRef<HTMLDivElement>(null);
  const opener = useRef<Element | null>(lastActivated ?? (typeof document === "undefined" ? null : document.activeElement));
  // The latest onClose without re-attaching the gesture listeners on every render (a re-render
  // mid-swipe would otherwise drop the gesture).
  const closeRef = useRef(onClose);
  closeRef.current = onClose;
  const nextRef = useRef(onNext);
  nextRef.current = onNext;
  const close = useRef<HTMLButtonElement>(null);

  // Focus: into the sheet on open, back to the pin (or whatever opened it) on close.
  useEffect(() => {
    close.current?.focus({ preventScroll: true });
    const back = opener.current;
    // Maps redraw their markers while the sheet is open: fall back to the pin with the same label.
    // Map pins are named by their text (no aria-label), so match either.
    const name = (element: Element) => element.getAttribute("aria-label") ?? element.textContent?.trim() ?? "";
    const label = back instanceof HTMLElement ? name(back) : null;
    const restore = () => {
      const target = back instanceof HTMLElement && back.isConnected ? back
        : label ? [...document.querySelectorAll<HTMLElement>('button, a, [role="button"]')].find((element) => name(element) === label) : null;
      target?.focus({ preventScroll: true });
    };
    // Again once the map has settled: it may replace the marker right after the sheet closes.
    const lost = () => !document.activeElement || document.activeElement === document.body || !document.activeElement.isConnected
      || (!!label && name(document.activeElement) === label && !document.activeElement.matches(":focus"));
    return () => {
      restore();
      requestAnimationFrame(() => { if (lost()) restore(); });
      setTimeout(() => { if (lost()) restore(); }, 150);
    };
  }, []);

  // Swipe down to close, from the top of the sheet (or anywhere while it is scrolled to the top).
  useEffect(() => {
    const sheet = head.current?.closest("dialog");
    if (!sheet) return;
    let start: { y: number; t: number; id: number } | null = null;
    let offset = 0;
    let touch: { x: number; y: number; scroll: number } | undefined;
    function startTouch(event: TouchEvent) {
      const first = event.touches[0];
      if (!nextRef.current || event.touches.length !== 1 || !first ||
          (event.target as Element).closest("button, a, input, textarea, select, video, [role=slider]")) {
        touch = undefined;
        return;
      }
      touch = { x: first.clientX, y: first.clientY, scroll: sheet!.scrollTop };
    }
    function endTouch(event: TouchEvent) {
      const start = touch;
      touch = undefined;
      const end = event.changedTouches[0];
      if (!start || !end || event.touches.length || Math.abs(sheet!.scrollTop - start.scroll) > 4) return;
      const up = start.y - end.clientY;
      if (up >= CLOSE_DISTANCE && up > 2 * Math.abs(start.x - end.clientX)) nextRef.current?.();
    }
    const cancelTouch = () => { touch = undefined; };
    sheet.addEventListener("touchstart", startTouch, { passive: true });
    sheet.addEventListener("touchend", endTouch, { passive: true });
    sheet.addEventListener("touchcancel", cancelTouch, { passive: true });
    const down = (event: PointerEvent) => {
      if (event.pointerType === "mouse" || sheet.scrollTop > 0) return;
      if ((event.target as Element).closest("button, a, input, textarea, select, video, [role=slider]")) return;
      start = { y: event.clientY, t: performance.now(), id: event.pointerId };
      offset = 0;
    };
    const move = (event: PointerEvent) => {
      if (!start || event.pointerId !== start.id) return;
      offset = Math.max(0, event.clientY - start.y);
      sheet.style.translate = offset ? `0 ${offset}px` : "";
    };
    const up = (event: PointerEvent) => {
      if (!start || event.pointerId !== start.id) return;
      const speed = offset / Math.max(1, performance.now() - start.t);
      start = null;
      if (offset > CLOSE_DISTANCE || (offset > 24 && speed > CLOSE_VELOCITY)) {
        if (reducedMotion()) closeRef.current();
        else sheet.animate([{ translate: `0 ${offset}px` }, { translate: "0 100%" }], { duration: 160, easing: "ease-in" }).onfinish = () => closeRef.current();
      } else sheet.style.translate = "";
    };
    sheet.addEventListener("pointerdown", down);
    window.addEventListener("pointermove", move, { passive: true });
    window.addEventListener("pointerup", up);
    window.addEventListener("pointercancel", up);
    return () => {
      sheet.removeEventListener("touchstart", startTouch);
      sheet.removeEventListener("touchend", endTouch);
      sheet.removeEventListener("touchcancel", cancelTouch);
      sheet.removeEventListener("pointerdown", down);
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", up);
      window.removeEventListener("pointercancel", up);
    };
  }, []);

  return (
    <Modal
      aria-label={label}
      onClose={onClose}
      className="post-sheet"
      data-component="PostSheet"
      animateOpening={false}
      // A tap on the backdrop (outside the sheet) closes it.
      onClick={(event) => { if (event.target === event.currentTarget) onClose(); }}
    >
      <div ref={head} className="post-sheet-head" data-component="PostSheet">
        <span className="post-sheet-grip" aria-hidden="true" />
        {onNext && <button type="button" className="post-sheet-next" aria-label={t("posts.a11yNextMedia")} onClick={onNext}>
          <svg width="20" height="20" viewBox="0 0 20 20" aria-hidden="true"><path d="m5 7 5 5 5-5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" /></svg>
        </button>}
        <button ref={close} type="button" className="post-sheet-close" aria-label={closeLabel} onClick={onClose} data-component="PostSheet">{REFINED ? <Lucide name="x" size={20} /> : "×"}</button>
      </div>
      <div className="post-sheet-body stack" data-component="PostSheet">{children}</div>
    </Modal>
  );
}
