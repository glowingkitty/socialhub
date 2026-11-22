import { useEffect, useLayoutEffect, useRef, type ReactNode } from "react";
import { observable, useStore } from "#lib/store";
import { easeInOut, reducedMotion } from "#lib/motion";
import {
  ACTION_LABEL,
  ACTION_WIDTH,
  OPEN_WIDTH,
  SIDE_ACTIONS,
  lockInPoint,
  releaseTarget,
  rubberBand,
  sideOf,
  type ChatAction,
} from "#lib/chat-actions";
import type { Conversation } from "#lib/types";
import "./ChatSwipeRow.css";

/** Only one row is open at a time. */
export const swipeRows = observable({ openId: "" });

const ICONS: Record<ChatAction, ReactNode> = {
  unread: <path d="M4 6h16v12H4zM4 7l8 6 8-6" />,
  pin: <path d="M14 3l7 7-3 1-4 4 1 5-2 1-4-5-5 5-1-1 5-5-5-4 1-2 5 1 4-4z" />,
  remind: <path d="M12 21a2 2 0 0 0 2-2h-4a2 2 0 0 0 2 2zM18 16V11a6 6 0 0 0-12 0v5l-2 2h16z" />,
  archive: <path d="M3 4h18v4H3zM5 8v12h14V8M10 12h4" />,
  delete: <path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6" />,
  mute: <path d="M11 5 6 9H3v6h3l5 4zM16 9l6 6M22 9l-6 6" />,
};
/** Accessible names of the action buttons. */
export function actionName(action: ChatAction, chat: Conversation, now: Date) {
  const label = ACTION_LABEL(action, chat, now);
  return { Read: "Mark as read", Unread: "Mark as unread", Remind: "Set a reminder" }[label] ?? label;
}

interface Props {
  chat: Conversation;
  now: Date;
  onAction: (action: ChatAction, via: "swipe" | "button") => void;
  /** Opens the ⋯ menu at a point (right-click) or under the ⋯ button. */
  onMenu: (anchor: { x: number; y: number }, opener: HTMLElement) => void;
  children: ReactNode;
}

/**
 * A chat row that follows the finger: swipe right reveals Unread → Pin → Remind, swipe
 * left Archive → Delete → Mute. Release partway: the row snaps open with the buttons
 * tappable. Past the lock-in point the first button expands over the row and its action
 * runs on release. Vertical movement belongs to the page (axis lock); a horizontal
 * touchpad scroll swipes too. Desktop also gets a hover "⋯" and a right-click menu.
 */
export default function ChatSwipeRow({ chat, now, onAction, onMenu, children }: Props) {
  useStore();
  const root = useRef<HTMLDivElement>(null);
  const content = useRef<HTMLDivElement>(null);
  const offset = useRef(0);
  const suppressClick = useRef(false);
  const handlers = useRef({ onAction });
  handlers.current = { onAction };
  const open = swipeRows.openId === chat.id;

  // Paint an offset: the row, the revealed side, the armed (locked-in) state.
  function paint(value: number) {
    offset.current = value;
    const node = root.current;
    if (!node || !content.current) return;
    content.current.style.transform = value ? `translateX(${value}px)` : "";
    node.style.setProperty("--reveal", `${Math.abs(value)}px`);
    node.dataset.side = value > 0 ? "start" : value < 0 ? "end" : "";
    const armed = Math.abs(value) >= lockInPoint(node.clientWidth);
    if (armed !== (node.dataset.armed === "true")) {
      node.dataset.armed = String(armed);
      // The lock-in point: a short haptic tick where supported.
      if (armed) navigator.vibrate?.(10);
    }
  }
  // Spring the row to a resting offset (ease-in-out; instant with reduced motion).
  function settle(target: number) {
    const from = offset.current;
    paint(target);
    if (reducedMotion() || from === target || !content.current) return;
    content.current.animate([{ transform: `translateX(${from}px)` }, { transform: `translateX(${target}px)` }], {
      duration: 240,
      easing: easeInOut,
    });
  }
  function release() {
    const node = root.current;
    if (!node) return;
    const value = offset.current;
    const target = releaseTarget(value, node.clientWidth);
    if (target === "full") {
      const action = SIDE_ACTIONS[sideOf(value)][0];
      settle(0);
      if (swipeRows.openId === chat.id) swipeRows.openId = "";
      handlers.current.onAction(action, "swipe");
      return;
    }
    if (target === "open") {
      settle(value > 0 ? OPEN_WIDTH : -OPEN_WIDTH);
      swipeRows.openId = chat.id;
      return;
    }
    settle(0);
    if (swipeRows.openId === chat.id) swipeRows.openId = "";
  }

  // Another row opened (or this one was closed from outside): snap back.
  useLayoutEffect(() => {
    if (!open && offset.current) settle(0);
  }, [open]);

  // Pointer drag with axis lock: horizontal moves swipe, vertical ones scroll the page.
  useEffect(() => {
    const node = root.current!;
    let start: { x: number; y: number; base: number; id: number } | null = null;
    let axis: "x" | "y" | null = null;
    const down = (event: PointerEvent) => {
      if (event.button !== 0 || (event.target as HTMLElement).closest(".swipe-action, .row-more, .row-reminder")) return;
      start = { x: event.clientX, y: event.clientY, base: offset.current, id: event.pointerId };
      axis = null;
    };
    const move = (event: PointerEvent) => {
      if (!start || event.pointerId !== start.id) return;
      const dx = event.clientX - start.x;
      const dy = event.clientY - start.y;
      if (!axis) {
        if (Math.abs(dx) < 8 && Math.abs(dy) < 8) return;
        axis = Math.abs(dx) > Math.abs(dy) ? "x" : "y";
        if (axis === "y") {
          start = null;
          return;
        }
        node.setPointerCapture?.(event.pointerId);
        node.dataset.dragging = "true";
        if (swipeRows.openId && swipeRows.openId !== chat.id) swipeRows.openId = "";
      }
      // 1:1 with the finger, rubber-band past the full-swipe point.
      paint(rubberBand(start.base + dx, node.clientWidth * 0.9));
    };
    const up = (event: PointerEvent) => {
      if (!start || event.pointerId !== start.id) return;
      const dragged = axis === "x";
      start = null;
      axis = null;
      delete node.dataset.dragging;
      if (dragged) {
        // Swallow the click a mouse drag ends with (touch drags have none): only for now.
        suppressClick.current = true;
        window.setTimeout(() => (suppressClick.current = false), 0);
        release();
      }
    };
    const cancel = () => {
      if (start && axis === "x") release();
      start = null;
      axis = null;
      delete node.dataset.dragging;
    };
    // Horizontal touchpad scroll swipes as well; it releases when the scroll stops.
    let wheelTimer = 0;
    const wheel = (event: WheelEvent) => {
      if (Math.abs(event.deltaX) <= Math.abs(event.deltaY) || !event.deltaX) return;
      event.preventDefault();
      if (swipeRows.openId && swipeRows.openId !== chat.id) swipeRows.openId = "";
      paint(rubberBand(offset.current - event.deltaX, node.clientWidth * 0.9));
      clearTimeout(wheelTimer);
      wheelTimer = window.setTimeout(release, 160);
    };
    node.addEventListener("pointerdown", down);
    node.addEventListener("pointermove", move);
    node.addEventListener("pointerup", up);
    node.addEventListener("pointercancel", cancel);
    node.addEventListener("wheel", wheel, { passive: false });
    return () => {
      clearTimeout(wheelTimer);
      node.removeEventListener("pointerdown", down);
      node.removeEventListener("pointermove", move);
      node.removeEventListener("pointerup", up);
      node.removeEventListener("pointercancel", cancel);
      node.removeEventListener("wheel", wheel);
    };
  }, [chat.id]);

  // While open: a tap anywhere else closes it.
  useEffect(() => {
    if (!open) return;
    const outside = (event: PointerEvent) => {
      if (!root.current?.contains(event.target as Node)) swipeRows.openId = "";
    };
    document.addEventListener("pointerdown", outside, true);
    return () => document.removeEventListener("pointerdown", outside, true);
  }, [open]);

  return (
    <div
      ref={root}
      className="chat-swipe-row"
      data-chat-id={chat.id}
      data-open={open || undefined}
      onClickCapture={(event) => {
        // A drag isn't a tap; a tap on an open row just closes it.
        if (suppressClick.current) {
          // The click that ends a drag: swallowed (the row stays as the release left it).
          suppressClick.current = false;
          event.preventDefault();
          event.stopPropagation();
        } else if (open && !(event.target as HTMLElement).closest(".swipe-action, .row-more, .row-reminder")) {
          event.preventDefault();
          event.stopPropagation();
          swipeRows.openId = "";
        }
      }}
      // A mouse drag swipes the row; never a native drag of the avatar image.
      onDragStart={(event) => event.preventDefault()}
      onContextMenu={(event) => {
        event.preventDefault();
        onMenu({ x: event.clientX, y: event.clientY }, event.currentTarget);
      }}
      data-component="ChatSwipeRow"
    >
      {(["start", "end"] as const).map((rowSide) => (
        <div key={rowSide} className={`swipe-actions ${rowSide}`} aria-hidden={!open || undefined} data-component="ChatSwipeRow">
          {SIDE_ACTIONS[rowSide].map((action, index) => (
            <button
              key={action}
              type="button"
              className={`swipe-action ${action}`}
              style={{ ["--slot" as string]: index, ["--width" as string]: `${ACTION_WIDTH}px` }}
              aria-label={actionName(action, chat, now)}
              tabIndex={open ? 0 : -1}
              onClick={() => {
                swipeRows.openId = "";
                settle(0);
                onAction(action, "button");
              }}
              data-component="ChatSwipeRow"
            >
              <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" strokeLinecap="round">
                {ICONS[action]}
              </svg>
              <span>{ACTION_LABEL(action, chat, now)}</span>
            </button>
          ))}
        </div>
      ))}
      <div ref={content} className="swipe-content" data-component="ChatSwipeRow">
        {children}
        {/* Desktop: the same actions from a hover "⋯" (also reachable by keyboard). */}
        <button
          type="button"
          className="row-more"
          aria-label={`More actions for ${chat.title}`}
          aria-haspopup="menu"
          onClick={(event) => {
            const box = event.currentTarget.getBoundingClientRect();
            onMenu({ x: box.right, y: box.bottom }, event.currentTarget);
          }}
          data-component="ChatSwipeRow"
        >
          <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="currentColor">
            <circle cx="5" cy="12" r="2" />
            <circle cx="12" cy="12" r="2" />
            <circle cx="19" cy="12" r="2" />
          </svg>
        </button>
      </div>
    </div>
  );
}
