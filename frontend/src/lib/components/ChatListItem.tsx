import {
  Fragment,
  useEffect,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./ChatListItem.css";
import type { Conversation } from "#lib/types";
import { personById } from "#lib/demo";
import { avatarSrc } from "#lib/media";
interface Props {
  conversation: Conversation;
  selected?: boolean;
  compact?: boolean;
  /** Indicators from the chat actions: pinned first in the list, muted notifications. */
  pinned?: boolean;
  muted?: boolean;
  onOpen: () => void;
}
export default function ChatListItem(props: Props) {
  useStore();
  const { conversation, selected = false, compact = false, pinned = false, muted = false, onOpen } = props;
  let latest = conversation.messages.at(-1);
  return (
    <>
      <button
        data-pinch-open
        onClick={onOpen}
        aria-label={`Open conversation with ${conversation.title}${conversation.unread ? `, ${conversation.unread} unread messages` : ""}${pinned ? ", pinned" : ""}${muted ? ", muted" : ""}`}
        aria-current={selected ? "true" : undefined}
        className={[
          "chat-item",
          selected ? "selected" : "",
          compact ? "compact" : "",
        ]
          .filter(Boolean)
          .join(" ")}
        data-component="ChatListItem"
      >
        <img
          src={avatarSrc(personById(conversation.personIds[0]))}
          alt={""}
          className={["portrait"].filter(Boolean).join(" ")}
          data-component="ChatListItem"
        />
        <span
          className={["copy"].filter(Boolean).join(" ")}
          data-component="ChatListItem"
        >
          <span
            className={["heading"].filter(Boolean).join(" ")}
            data-component="ChatListItem"
          >
            <strong data-component="ChatListItem">{conversation.title}</strong>
            {pinned ? (
              <svg className="row-flag pinned" viewBox="0 0 24 24" width="14" height="14" aria-hidden="true" fill="currentColor" data-component="ChatListItem">
                <path d="M14 3l7 7-3 1-4 4 1 5-2 1-4-5-5 5-1-1 5-5-5-4 1-2 5 1 4-4z" />
              </svg>
            ) : null}
            {muted ? (
              <svg className="row-flag muted" viewBox="0 0 24 24" width="14" height="14" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" data-component="ChatListItem">
                <path d="M11 5 6 9H3v6h3l5 4zM16 9l6 6M22 9l-6 6" />
              </svg>
            ) : null}
            <time data-component="ChatListItem">{latest?.time ?? "New"}</time>
          </span>
          <span
            className={["excerpt"].filter(Boolean).join(" ")}
            data-component="ChatListItem"
          >
            {latest?.text ?? "Start a conversation. Say hello!"}
          </span>
        </span>
        {conversation.unread ? (
          <>
            <span
              aria-hidden={"true"}
              className={["unread"].filter(Boolean).join(" ")}
              data-component="ChatListItem"
            >
              {conversation.unread}
            </span>
          </>
        ) : null}
      </button>
    </>
  );
}
