import { useEffect, useLayoutEffect, useRef } from "react";
import { createPortal } from "react-dom";
import type { ChatAction } from "#lib/chat-actions";
import { ACTION_LABEL, isMuted } from "#lib/chat-actions";
import { t } from "#lib/i18n";
import type { Conversation } from "#lib/types";
import { actionName } from "./ChatSwipeRow";
import "./ChatActionsMenu.css";

const ORDER: ChatAction[] = ["unread", "pin", "remind", "archive", "delete", "mute"];

interface Props {
  chat: Conversation;
  now: Date;
  anchor: { x: number; y: number };
  /** Focus goes back here when the menu closes. */
  opener: HTMLElement | null;
  onAction: (action: ChatAction) => void;
  onClose: () => void;
}

/**
 * The six chat actions as a menu (hover "⋯" or right-click): arrow keys, Home/End,
 * Escape and outside clicks close it, focus returns to where it was opened.
 */
export default function ChatActionsMenu({ chat, now, anchor, opener, onAction, onClose }: Props) {
  const menu = useRef<HTMLDivElement>(null);
  const items = () => [...(menu.current?.querySelectorAll<HTMLButtonElement>("[role=menuitem]") ?? [])];
  function close(restore = true) {
    onClose();
    if (restore) opener?.focus({ preventScroll: true });
  }
  useLayoutEffect(() => {
    const node = menu.current!;
    // Keep it on screen.
    const box = node.getBoundingClientRect();
    const left = Math.max(8, Math.min(anchor.x - box.width, innerWidth - box.width - 8));
    const top = Math.max(8, Math.min(anchor.y, innerHeight - box.height - 8));
    node.style.left = `${left}px`;
    node.style.top = `${top}px`;
    items()[0]?.focus({ preventScroll: true });
  }, []);
  useEffect(() => {
    const outside = (event: PointerEvent) => {
      if (!menu.current?.contains(event.target as Node)) close(false);
    };
    document.addEventListener("pointerdown", outside, true);
    return () => document.removeEventListener("pointerdown", outside, true);
  }, []);
  return createPortal(
    <div
      ref={menu}
      role="menu"
      aria-label={t("chats.a11yActionsFor", { name: chat.title })}
      className="chat-actions-menu"
      onKeyDown={(event) => {
        const list = items();
        const index = list.indexOf(document.activeElement as HTMLButtonElement);
        if (event.key === "Escape" || event.key === "Tab") {
          event.preventDefault();
          close();
        } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
          event.preventDefault();
          list[(index + (event.key === "ArrowDown" ? 1 : -1) + list.length) % list.length]?.focus();
        } else if (event.key === "Home" || event.key === "End") {
          event.preventDefault();
          list[event.key === "Home" ? 0 : list.length - 1]?.focus();
        }
      }}
      data-component="ChatActionsMenu"
    >
      {ORDER.map((action) => (
        <button
          key={action}
          type="button"
          role="menuitem"
          tabIndex={-1}
          className={`chat-menu-item ${action}`}
          onClick={() => {
            close();
            onAction(action);
          }}
          data-component="ChatActionsMenu"
        >
          <span className="chat-menu-dot" aria-hidden="true" />
          {/* "Mark as unread/read"; the others by their short label, "…" where a picker follows. */}
          {action === "unread" ? actionName(action, chat, now) : ACTION_LABEL(action, chat, now)}
          {action === "remind" || (action === "mute" && !isMuted(chat, now)) ? "…" : ""}
        </button>
      ))}
    </div>,
    document.body,
  );
}
