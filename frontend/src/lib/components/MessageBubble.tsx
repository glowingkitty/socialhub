import { Fragment, useEffect, useLayoutEffect, useRef, type CSSProperties, type ReactNode } from "react";
import { usePostClock } from "#lib/post-time";
import { reducedMotion } from "#lib/motion";
import { disappearsIn } from "#lib/disappearing";
import { useStore } from "#lib/store";
import { avatarSrc, fnv1a } from "#lib/media";
import { messageClock, messageTime, messageTextParts } from "#lib/message-presentation";
import { standaloneChatLink } from "#lib/link-preview";
import "./MessageBubble.css";
import type { Message } from "#lib/types";
import SpokenText from "./SpokenText";
import { canSpeakMessage, speechOwner as speechOwnerOf, useChatSpeech } from "#lib/chat-speech";
import { useSharedSummary } from "#lib/summaries";
import MessageSummary from "./MessageSummary";
import StickerMessage from "./StickerMessage";
import ChatLinkCard from "./ChatLinkCard";
import ChatPlaceCard from "./ChatPlaceCard";
import { messagePlace } from "#lib/chat-place";
import MentionCard, { mentionCover, mentionPictureType } from "./MentionCard";
import { REFINED } from "#lib/refined";
import Lucide from "./Lucide";
import TypePicture from "./TypePicture";
import SharedItemCard from "./SharedItemCard";
import { messageShared } from "#lib/shared-items";
import { mentionParts, mentionsInText } from "#lib/chat-mentions";
import type { MessageMention, SharedItem } from "#lib/types";
import { t } from "#lib/i18n";
interface Props {
  /** The chat (own-pack stickers decrypt from the message; sticker reports name the chat). */
  chatId?: string;
  message: Message;
  own: boolean;
  selectingText?: boolean;
  coverImportedSticker?: boolean;
  animateSend?: () => boolean;
  authorName?: string;
  authorAvatar?: string;
  authorColor?: number;
  /** Group chats: tapping the author's name or photo opens their profile. */
  onAuthor?: () => void;
  /** Photos and videos (ChatMediaGrid), above the caption. */
  media?: ReactNode;
  quote?: ReactNode;
  request?: boolean;
  suppliedSummary?: readonly string[];
  /** Tapping a mentioned space or event opens its page. */
  onMention?: (mention: MessageMention) => void;
  /** Tapping a shared post opens it full screen; events, spaces and projects open their page. */
  onShared?: (item: SharedItem) => void;
}
export default function MessageBubble(props: Props) {
  useStore();
  const { message, own, authorName, authorAvatar, media, chatId, quote } = props;
  const bubble = useRef<HTMLDivElement>(null);
  const { animateSend } = props;
  useLayoutEffect(() => {
    if (!animateSend?.() || !bubble.current || reducedMotion()) return;
    bubble.current.animate([{ scale: ".94", transformOrigin: "right bottom" }, { scale: "1", transformOrigin: "right bottom" }],
      { duration: 210, easing: "cubic-bezier(.2,.7,.3,1)" });
  }, [animateSend]);
  const author = own ? undefined : authorName;
  const color = props.authorColor ?? fnv1a(message.authorId) % 8;
  const customHue = color >= 8 ? ((color - 8) * 137.508) % 360 : undefined;
  const avatar = author ? avatarSrc({ id: message.authorId, name: author, avatar: authorAvatar ?? "" }) : undefined;
  const edit = message.editedAt !== undefined ? new Date(message.editedAt) : undefined;
  const clock = usePostClock();
  const time = REFINED ? messageClock(message) : messageTime(message, clock);
  // Only mentions still named in the (possibly edited) text count.
  const mentions = message.deleted || message.sticker ? [] : mentionsInText(message.text, message.mentions ?? []);
  // A shared post, event, space or project shows as its card instead of the link
  // (docs/specs/chat-shared-items.md).
  const shared = media ? undefined : messageShared(message);
  const place = media ? undefined : messagePlace(message);
  // Read-aloud belongs to the message, not this bubble: leaving the chat keeps it reading.
  const speechOwner = speechOwnerOf(chatId, message.id);
  const playback = useChatSpeech(speechOwner);
  const spokenText = !props.request && canSpeakMessage(message);
  const sharedText = useSharedSummary(message.id, "text");

  // Refined: a mentioned project shows its picture and name on top of the bubble, so its name
  // isn't repeated where the text starts or ends with it.
  const projects = REFINED && !media ? mentions.filter(({ kind }) => kind === "project") : [];
  const runs = mentionParts(message.text, mentions);
  let skipped = 0;
  if (projects.length && !props.selectingText) {
    const named = (run?: (typeof runs)[number]) => run?.mention?.kind === "project" || (run && !run.mention && !run.text.trim());
    while (named(runs[0])) skipped += runs.shift()!.text.length;
    while (named(runs.at(-1))) runs.pop();
    const first = runs[0];
    if (first && !first.mention) {
      const text = first.text.trimStart();
      skipped += first.text.length - text.length;
      runs[0] = { ...first, text };
    }
  }

  function messageBody() {
    let offset = skipped;
    function speechText(text: string) {
      const start = offset;
      offset += text.length;
      return <Fragment key={start}><SpokenText text={text} through={playback === undefined ? undefined : playback.offset - start} /></Fragment>;
    }
    if (props.selectingText) return <p data-component="MessageBubble" data-message-selectable>{message.text}</p>;
    return (
      <p data-component="MessageBubble" data-message-selectable className={playback ? "speech-progress" : undefined}>{runs.map((run, runIndex) => run.mention ? (
        props.onMention ? <button key={`m${runIndex}`} type="button" className="mention-inline" data-component="MessageBubble"
          aria-label={t(run.mention.kind === "space" ? "chats.a11yOpenSpace" : "chats.a11yOpenEvent", { name: run.mention.name })}
          onClick={(event) => { event.stopPropagation(); props.onMention!(run.mention!); }}>{spokenText ? speechText(run.text) : run.text}</button>
          : <strong key={`m${runIndex}`} className="mention-inline" data-component="MessageBubble">{spokenText ? speechText(run.text) : run.text}</strong>
      ) : messageTextParts(run.text).map((part, index) => {
        const text = spokenText ? speechText(part.text) : part.text;
        if (!part.href) return text;
        const external = new URL(part.href).origin !== location.origin;
        return <a key={`${runIndex}-${index}`} href={part.href} target={external ? "_blank" : undefined}
          rel={external ? "noopener noreferrer" : undefined}>{text}</a>;
      }))}</p>
    );
  }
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
          ref={bubble}
          className={["bubble", message.sticker ? "sticker" : "", media ? "has-media" : "", projects.length ? "has-project" : ""].filter(Boolean).join(" ")}
          data-component="MessageBubble"
        >
          {author && props.onAuthor ? (
            <button type="button" className="message-author-name" aria-label={t("chats.a11yOpenProfileOf", { name: author })}
              onClick={(event) => { event.stopPropagation(); props.onAuthor!(); }} data-component="MessageBubble">
              <strong data-component="MessageBubble" data-author-color={color}
                style={customHue === undefined ? undefined : { "--message-author-hue": customHue } as CSSProperties}>{author}</strong>
            </button>
          ) : author && <strong data-component="MessageBubble" data-author-color={color}
            style={customHue === undefined ? undefined : { "--message-author-hue": customHue } as CSSProperties}>{author}</strong>}
          {message.forwarded && <small>{t("chats.forwarded")}</small>}
          {message.messageRequest && <small data-testid="message-request-label">{t("chats.messageRequest")}</small>}
          {projects.map((project) => {
            const inside = <>
              <span className="bubble-project-picture">{mentionCover(project) ? <img src={mentionCover(project)} alt="" /> : <TypePicture type={mentionPictureType(project)} />}</span>
              <span className="bubble-project-name"><Lucide name="folder-kanban" size={18} /><span dir="auto">{project.name}</span></span>
            </>;
            return props.onMention ? <button key={project.id} type="button" className="bubble-project" aria-label={t("chats.a11yOpenProject", { name: project.name })}
              onClick={(event) => { event.stopPropagation(); props.onMention!(project); }}>{inside}</button> : <div key={project.id} className="bubble-project">{inside}</div>;
          })}
          {!message.deleted && quote}
          {!message.deleted && media}
          {/* A call transcript's text is its title, which the transcript item already shows. */}
          {message.deleted ? (
            <p className="deleted-message" data-component="MessageBubble"><span aria-hidden="true">{message.copiesDiffer ? "⚠️" : "🗑"}</span> {t(message.copiesDiffer ? "chats.copiesDiffer" : "chats.thisMessageDeleted")}</p>
          ) : projects.length && !runs.length ? null : media && (!message.text || message.callTranscript || message.callSummary) ? null : message.sticker ? (
            <StickerMessage sticker={message.sticker} messageId={message.id} chatId={chatId} own={own} coverImported={props.coverImportedSticker} />
          ) : props.selectingText ? messageBody() : place ? (
            <ChatPlaceCard place={place} />
          ) : shared ? (
            <SharedItemCard item={shared} text={message.text} onOpen={props.onShared} />
          ) : !media && !message.attachment && standaloneChatLink(message.text) ? (
            <ChatLinkCard text={message.text} preview={message.linkPreview} />
          ) : (
            chatId && !message.callTranscript && !message.callSummary && !message.expiry ? (
              <MessageSummary key={message.text} chatId={chatId} messageId={message.id} part="text" shared={sharedText} text={message.text}
                suppliedSummary={props.suppliedSummary} followingPlayback={!!playback}>
                {messageBody()}
              </MessageSummary>
            ) : messageBody()
          )}
          {mentions.length > projects.length && (
            <div className="mention-cards" data-component="MessageBubble">
              {mentions.filter((mention) => !projects.includes(mention)).map((mention) => <MentionCard key={`${mention.kind}:${mention.id}`} mention={mention} onOpen={props.onMention} />)}
            </div>
          )}
          <div className="bubble-footer" data-component="MessageBubble">
          <time data-component="MessageBubble" dateTime={message.sentAt}
            title={edit?.toLocaleString()}>{message.expiresAt ? (
              // Disappearing messages (docs/specs/disappearing-messages.md): a small timer glyph.
              <svg className="bubble-timer" data-testid="message-timer" role="img" aria-label={disappearsIn(message.expiresAt)}
                viewBox="0 0 24 24" width="11" height="11" data-component="MessageBubble">
                <title>{disappearsIn(message.expiresAt)}</title>
                <circle cx="12" cy="13" r="8" fill="none" stroke="currentColor" strokeWidth="2.2" strokeDasharray="3.4 2.4" />
                <path d="M12 9v4.4l2.8 1.6" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" />
              </svg>
            ) : null}{time}{edit || message.edited ? <>{" · "}{t("chats.edited")}</> : null}</time>
          </div>
        </div>
      </div>
  );
}
