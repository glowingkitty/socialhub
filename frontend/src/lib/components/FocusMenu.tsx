import { useEffect, useLayoutEffect, useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import Modal from "#lib/Modal";
import { reducedMotion } from "#lib/motion";
import "./FocusMenu.css";

/** Where the menu attaches: a point (pointer, or a button's corner) and which side of it the menu grows from. */
export interface FocusMenuAnchor {
  x: number;
  y: number;
  /** "end": the menu's right edge sits at x (a ••• button); "start": its left edge does (a pointer). */
  align?: "start" | "end";
}

/** Closing animation length; the parent unmounts the menu once it ends. */
export const focusMenuCloseMs = 170;

interface Props {
  label: string;
  anchor?: FocusMenuAnchor;
  /** Focus goes back here when the menu closes. */
  opener?: HTMLElement | null;
  onClose: () => void;
  className?: string;
  /** Called with `close`: `close(after)` runs `after` at once (keeping the user gesture) and animates out. */
  children: (close: (after?: () => void) => void) => ReactNode;
}

/**
 * The shared context-menu surface of messages, posts and comments (owner feedback, 3 Dec 2026):
 * a modal layer that blurs and dims everything behind the menu, opens and closes with a short
 * scale-and-fade (a crossfade under reduced motion), and closes on Escape or a tap anywhere
 * outside the menu. The tap is absorbed by the layer, so the opener underneath never reopens it.
 */
export default function FocusMenu({ label, anchor, opener, onClose, className, children }: Props) {
  const panel = useRef<HTMLDivElement>(null);
  const [closing, setClosing] = useState(false);
  const done = useRef(false);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);
  function close(after?: () => void) {
    if (done.current) return;
    done.current = true;
    after?.();
    const finish = () => {
      onClose();
      if (!after) requestAnimationFrame(() => { if (opener?.isConnected) opener.focus({ preventScroll: true }); });
    };
    if (reducedMotion()) finish();
    else {
      setClosing(true);
      timer.current = setTimeout(finish, focusMenuCloseMs);
    }
  }
  useLayoutEffect(() => {
    const node = panel.current!;
    function place() {
      const { offsetWidth: width, offsetHeight: height } = node;
      if (!anchor) {
        node.style.left = `${Math.max(8, (innerWidth - width) / 2)}px`;
        node.style.top = `${Math.max(8, (innerHeight - height) / 2)}px`;
        return;
      }
      const end = anchor.align === "end";
      const left = Math.max(8, Math.min(end ? anchor.x - width : anchor.x, innerWidth - width - 8));
      // Below the anchor when it fits, otherwise above it, never off screen.
      const below = anchor.y + height <= innerHeight - 8;
      const top = Math.max(8, below ? anchor.y : Math.min(anchor.y - height, innerHeight - height - 8));
      node.style.left = `${left}px`;
      node.style.top = `${top}px`;
      node.style.transformOrigin = `${end ? "right" : "left"} ${below ? "top" : "bottom"}`;
    }
    place();
    node.querySelector<HTMLElement>("[data-autofocus], [role=menuitem], button")?.focus({ preventScroll: true });
    // The menu can grow (the emoji search): keep it on screen.
    const observer = new ResizeObserver(place);
    observer.observe(node);
    return () => observer.disconnect();
  }, []);
  function arrows(event: KeyboardEvent) {
    if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return;
    const list = [...(panel.current?.querySelectorAll<HTMLElement>("[data-menu-item]") ?? [])];
    if (!list.length) return;
    event.preventDefault();
    const index = list.indexOf(document.activeElement as HTMLElement);
    list[(index + (event.key === "ArrowDown" ? 1 : -1) + list.length) % list.length]?.focus();
  }
  return <Modal aria-label={label} className="focus-menu" data-component="FocusMenu" data-state={closing ? "closing" : "open"}
    animateOpening={false} onClose={() => close()}
    onClick={(event) => { if (event.target === event.currentTarget) close(); }}
    onContextMenu={(event) => {
      // A second right click outside the menu closes it instead of opening the browser menu.
      if (event.target === event.currentTarget) { event.preventDefault(); close(); }
    }}>
    <div ref={panel} className={["focus-menu-panel", className].filter(Boolean).join(" ")} onKeyDown={arrows}>
      {children(close)}
    </div>
  </Modal>;
}
