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
import { stickerSrc } from "#lib/media";
interface Props {
  message: Message;
  own: boolean;
  authorName?: string;
}
export default function MessageBubble(props: Props) {
  useStore();
  const { message, own, authorName } = props;
  return (
    <>
      <div
        className={["message-row", own ? "own" : ""].filter(Boolean).join(" ")}
        data-component="MessageBubble"
      >
        <div
          className={["bubble", message.sticker ? "sticker" : ""].filter(Boolean).join(" ")}
          data-component="MessageBubble"
        >
          {authorName && !own ? (
            <>
              <strong data-component="MessageBubble">{authorName}</strong>
            </>
          ) : null}
          {message.sticker ? (
            <img
              className="sticker-image"
              src={stickerSrc(message.sticker)}
              alt={`Sticker: ${message.sticker.alt}`}
              width="144"
              height="144"
              decoding="async"
              data-component="MessageBubble"
            />
          ) : (
            <p data-component="MessageBubble">{message.text}</p>
          )}
          <time data-component="MessageBubble">{message.time}</time>
        </div>
      </div>
    </>
  );
}
