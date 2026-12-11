import { mentionDetail } from "#lib/chat-mentions";
import type { MessageMention } from "#lib/types";
import MentionIcon from "./MentionIcon";
import { t } from "#lib/i18n";
import "./MentionCard.css";

interface Props {
  mention: MessageMention;
  /** Opens the space or event page; without it the card is static (drafts, previews). */
  onOpen?: (mention: MessageMention) => void;
}

/**
 * A space or event named in a message (docs/specs/chat-mentions.md): icon, name, and the date
 * (events) or area (spaces) as the sender saw them. Tapping opens the detail page, which says
 * "not available" when the reader can't see it.
 */
export default function MentionCard({ mention, onOpen }: Props) {
  const contents = <>
    <span className="mention-card-mark" data-component="MentionCard"><MentionIcon kind={mention.kind} /></span>
    <span className="mention-card-text" data-component="MentionCard">
      <span className="mention-card-name" dir="auto">{mention.name}</span>
      <span className="mention-card-detail" dir="auto">{mentionDetail(mention)}</span>
    </span>
  </>;
  if (!onOpen) return <div className="mention-card" data-kind={mention.kind} data-component="MentionCard">{contents}</div>;
  return (
    <button type="button" className="mention-card" data-kind={mention.kind} data-component="MentionCard"
      aria-label={t(mention.kind === "space" ? "chats.a11yOpenSpace" : "chats.a11yOpenEvent", { name: mention.name })}
      onClick={(event) => { event.stopPropagation(); onOpen(mention); }}>
      {contents}
    </button>
  );
}
