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
interface Props {
  conversation: Conversation;
  selected?: boolean;
  compact?: boolean;
  onOpen: () => void;
}
export default function ChatListItem(props: Props) {
  useStore();
  const { conversation, selected = false, compact = false, onOpen } = props;
  let latest = conversation.messages.at(-1);
  return (
    <>
      <button
        onClick={onOpen}
        aria-label={`Open conversation with ${conversation.title}${conversation.unread ? `, ${conversation.unread} unread messages` : ""}`}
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
          src={personById(conversation.personIds[0]).avatar}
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
