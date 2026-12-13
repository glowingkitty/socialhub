import { useEffect, useLayoutEffect, useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import { createPortal } from "react-dom";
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
  /** A chat message remains in its original row while the menu follows its bubble. */
  messageAnchor?: { bubble: HTMLElement; own: boolean; media: boolean; status?: HTMLElement | null };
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
export default function FocusMenu({ label, anchor, opener, messageAnchor, onClose, className, children }: Props) {
  const panel = useRef<HTMLDivElement>(null);
  const backdrop = useRef<HTMLDivElement>(null);
  const touchStart = useRef<{ id: number; x: number; y: number } | null>(null);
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
      if (messageAnchor) {
        const { bubble, own, media, status } = messageAnchor;
        const rect = bubble.getBoundingClientRect();
        // Keep the selected bubble and its status in focus without lifting them out of the conversation.
        const leftEdge = Math.max(0, rect.left);
        const rightEdgeOfBubble = Math.min(innerWidth, rect.right);
        const topEdgeOfBubble = Math.max(0, rect.top);
        const bottomEdgeOfBubble = Math.min(innerHeight, Math.max(rect.bottom, status?.getBoundingClientRect().bottom ?? 0));
        const radius = Math.max(0, Math.min(16, rect.width / 2, rect.height / 2));
        if (backdrop.current && bottomEdgeOfBubble > topEdgeOfBubble && rightEdgeOfBubble > leftEdge) {
          const outer = `M0 0 H${innerWidth} V${innerHeight} H0 Z`;
          const hole = `M${leftEdge + radius} ${topEdgeOfBubble} H${rightEdgeOfBubble - radius}
            Q${rightEdgeOfBubble} ${topEdgeOfBubble} ${rightEdgeOfBubble} ${topEdgeOfBubble + radius}
            V${bottomEdgeOfBubble - radius}
            Q${rightEdgeOfBubble} ${bottomEdgeOfBubble} ${rightEdgeOfBubble - radius} ${bottomEdgeOfBubble}
            H${leftEdge + radius} Q${leftEdge} ${bottomEdgeOfBubble} ${leftEdge} ${bottomEdgeOfBubble - radius}
            V${topEdgeOfBubble + radius}
            Q${leftEdge} ${topEdgeOfBubble} ${leftEdge + radius} ${topEdgeOfBubble} Z`;
          backdrop.current.style.clipPath = `path(evenodd, "${outer} ${hole.replace(/\s+/g, " ")}")`;
        }
        const viewport = window.visualViewport;
        const topEdge = (viewport?.offsetTop ?? 0) + 8;
        const bottomEdge = (viewport?.offsetTop ?? 0) + (viewport?.height ?? innerHeight) - 8;
        const rightEdge = innerWidth - 8;
        const side = own ? rect.left - width + 10 : rect.right - 10;
        const beside = media && side >= 8 && side + width <= rightEdge;
        const below = Math.max(rect.bottom, status?.getBoundingClientRect().bottom ?? 0) + 6;
        const above = rect.top - 6;
        const roomBelow = bottomEdge - below;
        const roomAbove = above - topEdge;
        const naturalHeight = node.scrollHeight + node.offsetHeight - node.clientHeight;
        const fitsBelow = naturalHeight <= roomBelow || (naturalHeight > roomAbove && roomBelow >= roomAbove);
        const room = fitsBelow ? roomBelow : roomAbove;
        const limit = beside || room < 96 ? bottomEdge - topEdge : room;
        const visibleHeight = Math.min(naturalHeight, limit);
        node.style.maxHeight = `${limit}px`;
        const top = beside ? rect.top : room < 96 ? bottomEdge - visibleHeight : fitsBelow ? below : above - visibleHeight;
        const left = beside ? side : own ? rect.right - width : rect.left;
        node.style.left = `${Math.max(8, Math.min(left, rightEdge - width))}px`;
        node.style.top = `${Math.max(topEdge, Math.min(top, bottomEdge - visibleHeight))}px`;
        return;
      }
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
    node.querySelector<HTMLElement>("[data-autofocus], [role=menuitem]:not(:disabled), button:not(:disabled)")?.focus({ preventScroll: true });
    // The menu can grow (the emoji search): keep it on screen.
    const observer = new ResizeObserver(place);
    observer.observe(node);
    window.addEventListener("resize", place);
    window.visualViewport?.addEventListener("resize", place);
    if (messageAnchor) window.addEventListener("scroll", place, true);
    return () => {
      observer.disconnect();
      window.removeEventListener("resize", place);
      window.visualViewport?.removeEventListener("resize", place);
      if (messageAnchor) window.removeEventListener("scroll", place, true);
    };
  }, []);
  function arrows(event: KeyboardEvent) {
    if (!["ArrowDown", "ArrowUp", "Home", "End"].includes(event.key)) return;
    const list = [...(panel.current?.querySelectorAll<HTMLElement>("[data-menu-item]:not(:disabled)") ?? [])];
    if (!list.length) return;
    event.preventDefault();
    if (event.key === "Home" || event.key === "End") {
      list.at(event.key === "Home" ? 0 : -1)?.focus();
      return;
    }
    const index = list.indexOf(document.activeElement as HTMLElement);
    list[(index + (event.key === "ArrowDown" ? 1 : -1) + list.length) % list.length]?.focus();
  }
  if (messageAnchor) {
    return createPortal(
      <div className="chat-action-layer" role="dialog" aria-modal="true" aria-label={label} data-state={closing ? "closing" : "open"}
        onClick={(event) => { if (event.target === event.currentTarget) close(); }}
        onContextMenu={(event) => { event.preventDefault(); if (event.target === event.currentTarget) close(); }}
        onTouchStart={(event) => {
          const touch = event.touches.length === 1 ? event.touches[0] : null;
          touchStart.current = touch ? { id: touch.identifier, x: touch.clientX, y: touch.clientY } : null;
        }}
        onTouchCancel={() => { touchStart.current = null; }}
        onTouchEnd={(event) => {
          const start = touchStart.current;
          touchStart.current = null;
          if (!start) return;
          const touch = Array.from(event.changedTouches).find(({ identifier }) => identifier === start.id);
          if (!touch) return;
          const down = touch.clientY - start.y;
          if (down > 48 && down > Math.abs(touch.clientX - start.x) * 1.35) close();
        }}
        onKeyDown={(event) => {
          if (event.key === "Escape") { event.preventDefault(); event.stopPropagation(); close(); return; }
          if (event.key === "Tab") {
            const focusable = [...(panel.current?.querySelectorAll<HTMLElement>("button:not([disabled]), input") ?? [])];
            if (focusable.length) {
              const next = focusable.indexOf(document.activeElement as HTMLElement) + (event.shiftKey ? -1 : 1);
              event.preventDefault();
              focusable[(next + focusable.length) % focusable.length].focus();
            }
            return;
          }
          arrows(event);
        }}>
        <div ref={backdrop} className="chat-action-backdrop" aria-hidden="true" />
        <div ref={panel} className={["focus-menu-panel", className].filter(Boolean).join(" ")}>
          {children(close)}
        </div>
      </div>, document.body);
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
