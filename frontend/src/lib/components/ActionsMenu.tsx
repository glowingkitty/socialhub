import { useEffect, useLayoutEffect, useRef } from "react";
import { createPortal } from "react-dom";
import "./ChatActionsMenu.css";

export interface MenuAction {
  id: string;
  label: string;
  danger?: boolean;
  run: () => void;
}

interface Props {
  label: string;
  actions: MenuAction[];
  anchor: { x: number; y: number };
  /** Focus goes back here when the menu closes. */
  opener: HTMLElement | null;
  onClose: () => void;
}

/** A small action menu (post and profile options), styled and operated like the chat menu. */
export default function ActionsMenu({ label, actions, anchor, opener, onClose }: Props) {
  const menu = useRef<HTMLDivElement>(null);
  const items = () => [...(menu.current?.querySelectorAll<HTMLButtonElement>("[role=menuitem]") ?? [])];
  function close(restore = true) {
    onClose();
    if (restore) opener?.focus({ preventScroll: true });
  }
  useLayoutEffect(() => {
    const node = menu.current!;
    const box = node.getBoundingClientRect();
    node.style.left = `${Math.max(8, Math.min(anchor.x - box.width, innerWidth - box.width - 8))}px`;
    node.style.top = `${Math.max(8, Math.min(anchor.y, innerHeight - box.height - 8))}px`;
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
    <div ref={menu} role="menu" aria-label={label} className="chat-actions-menu" data-component="ChatActionsMenu"
      onKeyDown={(event) => {
        const list = items();
        const index = list.indexOf(document.activeElement as HTMLButtonElement);
        if (event.key === "Escape" || event.key === "Tab") {
          event.preventDefault();
          close();
        } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
          event.preventDefault();
          list[(index + (event.key === "ArrowDown" ? 1 : -1) + list.length) % list.length]?.focus();
        }
      }}>
      {actions.map((action) => (
        <button key={action.id} type="button" role="menuitem" tabIndex={-1} data-component="ChatActionsMenu"
          className={`chat-menu-item ${action.danger ? "delete" : "archive"}`}
          onClick={() => {
            close(false);
            action.run();
          }}>
          <span className="chat-menu-dot" aria-hidden="true" />
          {action.label}
        </button>
      ))}
    </div>,
    document.body,
  );
}
