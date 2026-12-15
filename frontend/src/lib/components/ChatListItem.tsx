import { messageTime } from "#lib/message-presentation";
import { usePostClock } from "#lib/post-time";
import {
  Fragment,
  useEffect,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { lastPreviewMessage } from "#lib/message-summary";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./ChatListItem.css";
import type { Conversation } from "#lib/types";
import { chatAvatar, isGroup, messagePreview } from "#lib/group-chats";
import { chatMetAt } from "#lib/chat-met";
import { useListVoiceTranscript } from "#lib/voice-transcripts";
import { t } from "#lib/i18n";
interface Props {
  conversation: Conversation;
  selected?: boolean;
  compact?: boolean;
  /** Indicators from the chat actions: pinned first in the list, muted notifications. */
  pinned?: boolean;
  muted?: boolean;
  /** Someone else wrote last: waiting for your reply (lib/reply-reminders.ts). Distinct from unread. */
  unanswered?: boolean;
  /** A call is running in this chat (a pulsing phone; docs/specs/calls.md). */
  inCall?: boolean;
  onOpen: () => void;
}
export default function ChatListItem(props: Props) {
  useStore();
  const { conversation, selected = false, compact = false, pinned = false, muted = false, unanswered = false, inCall = false, onOpen } = props;
  const now = usePostClock();
  // A shared AI summary belongs to its message: the list shows the message itself.
  const latest = lastPreviewMessage(conversation.messages);
  // A voice message without its own transcript: this account's saved one, once loaded.
  const fallbackTranscript = useListVoiceTranscript(conversation.id, latest);
  const voice = latest && !latest.deleted && !latest.text.trim()
    ? latest.media?.find((item) => item.kind === "audio")
    : undefined;
  const preview = latest ? messagePreview(latest, fallbackTranscript) : "";
  const excerpt = voice && !preview.startsWith("🎤") ? `🎤 ${preview}` : preview;
  // Where you met (your private note, on this device only): a muted "· X-Sign" after the name.
  const met = chatMetAt(conversation);
  return (
    <>
      <button
        data-pinch-open
        onClick={onOpen}
        aria-label={[
          t("chats.a11yOpenConversation", { name: conversation.title }),
          isGroup(conversation) ? t("chats.a11yRowGroup") : "",
          met ? t("chats.a11yRowMet", { place: met }) : "",
          conversation.unread ? t("chats.a11yRowUnread", { count: conversation.unread }) : "",
          unanswered ? t("chats.a11yRowWaiting") : "",
          pinned ? t("chats.a11yRowPinned") : "",
          muted ? t("chats.a11yRowMuted") : "",
          inCall ? t("chats.a11yRowCall") : "",
        ].join("")}
        aria-current={selected ? "true" : undefined}
        aria-describedby={latest ? `chat-excerpt-${conversation.id}` : undefined}
        className={[
          "chat-item",
          selected ? "selected" : "",
          compact ? "compact" : "",
          unanswered ? "unanswered" : "",
        ]
          .filter(Boolean)
          .join(" ")}
        data-component="ChatListItem"
      >
        <img
          src={chatAvatar(conversation)}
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
            <span className="name" data-component="ChatListItem">
              <strong data-component="ChatListItem">{conversation.title}</strong>
              {met ? <span className="met" title={t("chats.metAtTitle", { place: met })} data-component="ChatListItem">· {met}</span> : null}
            </span>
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
            {unanswered ? (
              <svg className="row-flag waiting" viewBox="0 0 24 24" width="14" height="14" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" data-component="ChatListItem">
                <path d="M9 14 4 9l5-5" />
                <path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11" />
              </svg>
            ) : null}
            {inCall ? (
              <span className="row-call" aria-hidden="true" data-component="ChatListItem">
                <svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor"><path d="M6.6 3.5h2.6l1.4 4.1-2 1.5a11.5 11.5 0 0 0 6.3 6.3l1.5-2 4.1 1.4v2.6a2 2 0 0 1-2.2 2A16.4 16.4 0 0 1 4.6 5.7a2 2 0 0 1 2-2.2Z" /></svg>
              </span>
            ) : null}
            <time dateTime={latest?.sentAt} data-component="ChatListItem">{latest ? messageTime(latest, now) : conversation.previewPending ? "" : t("chats.newBadge")}</time>
          </span>
          <span
            id={`chat-excerpt-${conversation.id}`}
            className={latest?.deleted ? "excerpt deleted" : "excerpt"}
            data-component="ChatListItem"
          >
            {latest ? excerpt
              : conversation.previewPending ? <span className="excerpt-pending" role="img" aria-label={t("chats.a11yLoadingLast")} data-component="ChatListItem" />
              : isGroup(conversation) ? t("chats.newGroupHello") : t("chats.startHello")}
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
