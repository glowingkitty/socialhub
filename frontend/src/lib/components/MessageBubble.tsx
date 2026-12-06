import { type CSSProperties, type ReactNode } from "react";
import { useStore } from "#lib/store";
import { avatarSrc, fnv1a } from "#lib/media";
import { messageEditedTime, messageTextParts } from "#lib/message-presentation";
import { standaloneChatLink } from "#lib/link-preview";
import "./MessageBubble.css";
import type { Message } from "#lib/types";
import StickerMessage from "./StickerMessage";
import ChatLinkCard from "./ChatLinkCard";
interface Props {
  /** The chat (own-pack stickers decrypt from the message; sticker reports name the chat). */
  chatId?: string;
  message: Message;
  own: boolean;
  authorName?: string;
  authorAvatar?: string;
  authorColor?: number;
  /** Group chats: tapping the author's name or photo opens their profile. */
  onAuthor?: () => void;
  /** Photos and videos (ChatMediaGrid), above the caption. */
  media?: ReactNode;
  quote?: ReactNode;
}
export default function MessageBubble(props: Props) {
  useStore();
  const { message, own, authorName, authorAvatar, media, chatId, quote } = props;
  const author = own ? undefined : authorName;
  const color = props.authorColor ?? fnv1a(message.authorId) % 8;
  const customHue = color >= 8 ? ((color - 8) * 137.508) % 360 : undefined;
  const avatar = author ? avatarSrc({ id: message.authorId, name: author, avatar: authorAvatar ?? "" }) : undefined;
  const edit = message.editedAt !== undefined ? new Date(message.editedAt) : undefined;
  const time = edit ? messageEditedTime(edit.getTime(), message.sentAt) : message.time;
  return (
      <div
        className={["message-row", own ? "own" : "", avatar ? "has-author" : ""].filter(Boolean).join(" ")}
        data-component="MessageBubble"
      >
        {avatar && props.onAuthor ? (
          // The name below is the accessible way to the profile; this is the same target for taps.
          <button type="button" className="message-author-avatar-button" tabIndex={-1} aria-hidden="true"
            onClick={(event) => { event.stopPropagation(); props.onAuthor!(); }} data-component="MessageBubble">
            <img className="message-author-avatar" src={avatar} alt="" draggable={false} />
          </button>
        ) : avatar && <img className="message-author-avatar" src={avatar} alt="" draggable={false} />}
        <div
          className={["bubble", message.sticker ? "sticker" : "", media ? "has-media" : ""].filter(Boolean).join(" ")}
          data-component="MessageBubble"
        >
          {author && props.onAuthor ? (
            <button type="button" className="message-author-name" aria-label={`Open ${author}’s profile`}
              onClick={(event) => { event.stopPropagation(); props.onAuthor!(); }} data-component="MessageBubble">
              <strong data-component="MessageBubble" data-author-color={color}
                style={customHue === undefined ? undefined : { "--message-author-hue": customHue } as CSSProperties}>{author}</strong>
            </button>
          ) : author && <strong data-component="MessageBubble" data-author-color={color}
            style={customHue === undefined ? undefined : { "--message-author-hue": customHue } as CSSProperties}>{author}</strong>}
          {message.forwarded && <small>Forwarded</small>}
          {message.messageRequest && <small data-testid="message-request-label">Message request</small>}
          {quote}
          {media}
          {/* A call transcript's text is its title, which the transcript item already shows. */}
          {media && (!message.text || message.callTranscript) ? null : message.sticker ? (
            <StickerMessage sticker={message.sticker} messageId={message.id} chatId={chatId} own={own} />
          ) : !media && !message.attachment && standaloneChatLink(message.text) ? (
            <ChatLinkCard text={message.text} preview={message.linkPreview} />
          ) : (
            <p data-component="MessageBubble">{messageTextParts(message.text).map((part, index) => {
              if (!part.href) return part.text;
              const external = new URL(part.href).origin !== location.origin;
              return <a key={index} href={part.href} target={external ? "_blank" : undefined}
                rel={external ? "noopener noreferrer" : undefined}>{part.text}</a>;
            })}</p>
          )}
          <time data-component="MessageBubble" dateTime={edit?.toISOString() ?? message.sentAt}
            title={edit?.toLocaleString()}>{edit ? `Edited ${time}` : message.edited ? "Edited" : time}</time>
        </div>
      </div>
  );
}
