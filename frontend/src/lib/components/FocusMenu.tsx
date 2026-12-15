import { useEffect, useLayoutEffect, useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import { createPortal } from "react-dom";
import Modal from "#lib/Modal";
import { reducedMotion } from "#lib/motion";
import { placeMessageMenu, type Box } from "#lib/message-menu-layout";
import "./FocusMenu.css";

/** The visible region for a message menu: the visual viewport inside the safe areas, above the tab bar. */
function visibleArea(): Box {
  const viewport = window.visualViewport;
  const top = viewport?.offsetTop ?? 0;
  const height = viewport?.height ?? innerHeight;
  const probe = document.createElement("div");
  probe.style.cssText = "position:fixed;visibility:hidden;pointer-events:none;padding:env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left)";
  document.body.append(probe);
  const safe = getComputedStyle(probe);
  const [safeTop, safeRight, safeBottom, safeLeft] = [safe.paddingTop, safe.paddingRight, safe.paddingBottom, safe.paddingLeft].map((value) => parseFloat(value) || 0);
  probe.remove();
  let bottom = top + height - safeBottom;
  const nav = document.querySelector<HTMLElement>(".bottom-nav");
  if (nav && nav.offsetParent !== null) {
    const navTop = nav.getBoundingClientRect().top;
    if (navTop > top + height / 2) bottom = Math.min(bottom, navTop);
  }
  const y = top + safeTop + 8;
  const x = safeLeft + 8;
  return { x, y, width: Math.max(0, innerWidth - safeRight - 8 - x), height: Math.max(0, bottom - 8 - y) };
}

/** A non-interactive copy of the message for the lifted preview (media keeps its current frame). */
function previewCopy(source: HTMLElement, width: number): HTMLElement {
  const copy = source.cloneNode(true) as HTMLElement;
  copy.inert = true;
  copy.style.removeProperty("visibility");
  copy.style.width = `${width}px`;
  copy.style.margin = "0";
  for (const element of [copy, ...copy.querySelectorAll<HTMLElement>("[id]")]) element.removeAttribute("id");
  copy.querySelectorAll("[data-testid]").forEach((element) => element.removeAttribute("data-testid"));
  copy.querySelectorAll<HTMLMediaElement>("video, audio").forEach((media) => { media.removeAttribute("autoplay"); media.muted = true; });
  const canvases = source.querySelectorAll("canvas");
  copy.querySelectorAll("canvas").forEach((canvas, index) => {
    const original = canvases[index];
    if (original?.width && original.height) canvas.getContext("2d")?.drawImage(original, 0, 0);
  });
  return copy;
}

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
  const preview = useRef<HTMLDivElement>(null);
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
        const { bubble, own, media } = messageAnchor;
        const source = bubble.closest<HTMLElement>(".message-row") ?? bubble;
        const row = source.getBoundingClientRect();
        const rect = bubble.getBoundingClientRect();
        // An unsent message's status (Sending…, Not sent · Retry) sits below the row: it lifts with
        // the message and the menu clears both.
        const status = messageAnchor.status?.isConnected ? messageAnchor.status : null;
        const line = status?.getBoundingClientRect();
        const box = line ? {
          left: Math.min(row.left, line.left), top: Math.min(row.top, line.top),
          right: Math.max(row.right, line.right), bottom: Math.max(row.bottom, line.bottom),
        } : row;
        const area = visibleArea();
        // scrollHeight is the full content height even while capped, so the scroll position stays.
        const naturalHeight = node.scrollHeight + node.offsetHeight - node.clientHeight;
        const layout = placeMessageMenu({ x: rect.left, y: box.top, width: rect.width, height: box.bottom - box.top },
          { width, height: naturalHeight }, area, own, media);
        const lifted = preview.current;
        if (lifted) {
          if (!lifted.firstChild) {
            for (const [element, at] of [[source, row], ...(status && line ? [[status, line] as const] : [])] as const) {
              const copy = previewCopy(element, at.width);
              copy.style.position = "absolute";
              copy.style.left = `${at.left - box.left}px`;
              copy.style.top = `${at.top - box.top}px`;
              lifted.append(copy);
            }
          }
          lifted.style.left = `${box.left}px`;
          lifted.style.top = `${layout.preview.y}px`;
          lifted.style.width = `${box.right - box.left}px`;
          lifted.style.height = `${layout.preview.height}px`;
          lifted.toggleAttribute("data-clipped", layout.previewClipped);
        }
        node.style.maxHeight = `${layout.menu.height}px`;
        node.style.left = `${layout.menu.x}px`;
        node.style.top = `${layout.menu.y}px`;
        fades();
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
    // The lifted copy replaces the original while the menu is open (no blurred duplicate behind it).
    const originals = messageAnchor ? [messageAnchor.bubble.closest<HTMLElement>(".message-row") ?? messageAnchor.bubble,
      messageAnchor.status ?? null].filter((element): element is HTMLElement => !!element) : [];
    originals.forEach((element) => element.style.setProperty("visibility", "hidden"));
    place();
    node.querySelector<HTMLElement>("[data-autofocus], [role=menuitem]:not(:disabled), button:not(:disabled)")?.focus({ preventScroll: true });
    // The menu can grow (the emoji search): keep it on screen.
    const observer = new ResizeObserver(place);
    observer.observe(node);
    window.addEventListener("resize", place);
    window.visualViewport?.addEventListener("resize", place);
    // The chat scrolling underneath moves the message; the menu's own scrolling doesn't.
    const scrolled = (event: Event) => { if (!(event.target instanceof Node && node.contains(event.target))) place(); };
    if (messageAnchor) window.addEventListener("scroll", scrolled, true);
    return () => {
      originals.forEach((element) => element.style.removeProperty("visibility"));
      observer.disconnect();
      window.removeEventListener("resize", place);
      window.visualViewport?.removeEventListener("resize", place);
      if (messageAnchor) window.removeEventListener("scroll", scrolled, true);
    };
  }, []);
  /** A soft fade at each edge where the scrolling menu has more items. */
  function fades() {
    const node = panel.current;
    if (!node) return;
    const more = node.scrollHeight - node.clientHeight > 1;
    node.toggleAttribute("data-fade-top", more && node.scrollTop > 1);
    node.toggleAttribute("data-fade-bottom", more && node.scrollTop + node.clientHeight < node.scrollHeight - 1);
  }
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
        <div ref={preview} className="chat-menu-preview" data-testid="chat-menu-preview" aria-hidden="true" />
        <div ref={panel} className={["focus-menu-panel", className].filter(Boolean).join(" ")} onScroll={fades}>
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
