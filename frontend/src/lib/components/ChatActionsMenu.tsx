import type { ChatAction } from "#lib/chat-actions";
import { ACTION_LABEL, isMuted } from "#lib/chat-actions";
import { t } from "#lib/i18n";
import type { Conversation } from "#lib/types";
import { actionName } from "./ChatSwipeRow";
import ActionsMenu from "./ActionsMenu";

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

/** The chat list exposes the same six actions as the swipe row. */
export default function ChatActionsMenu({ chat, now, anchor, opener, onAction, onClose }: Props) {
  return <ActionsMenu label={t("chats.a11yActionsFor", { name: chat.title })} anchor={anchor}
    opener={opener} onClose={onClose} actions={ORDER.map((action) => ({
      id: action,
      icon: action,
      label: (action === "unread" ? actionName(action, chat, now) : ACTION_LABEL(action, chat, now)) +
        (action === "remind" || (action === "mute" && !isMuted(chat, now)) ? "…" : ""),
      danger: action === "delete",
      run: () => onAction(action),
    }))} />;
}
