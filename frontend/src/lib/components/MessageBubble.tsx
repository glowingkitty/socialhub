import { shortPostId } from "#lib/post-share-route";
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
import "./MessageBubble.css";
import type { Message } from "#lib/types";
import StickerMessage from "./StickerMessage";
interface Props {
  /** The chat (own-pack stickers decrypt from the message; sticker reports name the chat). */
  chatId?: string;
  message: Message;
  own: boolean;
  authorName?: string;
  /** Photos and videos (ChatMediaGrid), above the caption. */
  media?: import("react").ReactNode;
  quote?: import("react").ReactNode;
}
export default function MessageBubble(props: Props) {
  useStore();
  const { message, own, authorName, media, chatId, quote } = props;
  const link = URL.canParse(message.text) ? new URL(message.text) : undefined;
  const postLink = link?.origin === location.origin && shortPostId(link.pathname);
  return (
    <>
      <div
        className={["message-row", own ? "own" : ""].filter(Boolean).join(" ")}
        data-component="MessageBubble"
      >
        <div
          className={["bubble", message.sticker ? "sticker" : "", media ? "has-media" : ""].filter(Boolean).join(" ")}
          data-component="MessageBubble"
        >
          {authorName && !own ? (
            <>
              <strong data-component="MessageBubble">{authorName}</strong>
            </>
          ) : null}
          {message.forwarded && <small>Forwarded</small>}
          {quote}
          {media}
          {media && !message.text ? null : message.sticker ? (
            <StickerMessage sticker={message.sticker} messageId={message.id} chatId={chatId} own={own} />
          ) : (
            <p data-component="MessageBubble">{postLink ? <a href={link.href}>{message.text}</a> : message.text}</p>
          )}
          <time data-component="MessageBubble">{message.edited ? "Edited · " : ""}{message.time}</time>
        </div>
      </div>
    </>
  );
}
