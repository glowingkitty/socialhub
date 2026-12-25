import { demo } from "#lib/demo";
import { itemProjects } from "#lib/gatherings";
import { postMedia } from "#lib/demo-post-store";
import { pictureSrc } from "#lib/media";
import { pictureType } from "#lib/type-pictures";
import { mentionDetail } from "#lib/chat-mentions";
import type { MessageMention } from "#lib/types";
import MentionIcon from "./MentionIcon";
import { t } from "#lib/i18n";
import "./MentionCard.css";

function mentioned(mention: MessageMention) {
  return mention.kind === "project"
    ? itemProjects.get(mention.id) ?? demo.projects.find(({ id }) => id === mention.id)
    : (mention.kind === "event" ? demo.events : demo.spaces).find(({ id }) => id === mention.id);
}
/** The mentioned item's own picture, when this device has it. */
export function mentionCover(mention: MessageMention): string | undefined {
  const item = mentioned(mention);
  const localCover = item && postMedia(item)[0];
  return localCover?.thumbnail || (item?.image ? pictureSrc(`${mention.kind}/${mention.id}`, item.image) : undefined);
}
/** Which drawn picture stands in without one. */
export const mentionPictureType = (mention: MessageMention) => pictureType((mentioned(mention) ?? {}) as Parameters<typeof pictureType>[0]);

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
  const openLabel = {
    space: "chats.a11yOpenSpace",
    event: "chats.a11yOpenEvent",
    project: "chats.a11yOpenProject",
  } as const;
  const cover = mentionCover(mention);
  const contents = <>
    <span className="mention-card-mark" data-component="MentionCard">{cover ? <img src={cover} alt="" loading="lazy" /> : <MentionIcon kind={mention.kind} />}</span>
    <span className="mention-card-text" data-component="MentionCard">
      <span className="mention-card-name" dir="auto">{mention.name}</span>
      <span className="mention-card-detail" dir="auto">{mentionDetail(mention)}</span>
    </span>
  </>;
  if (!onOpen) return <div className="mention-card" data-kind={mention.kind} data-component="MentionCard">{contents}</div>;
  return (
    <button type="button" className="mention-card" data-kind={mention.kind} data-component="MentionCard"
      aria-label={t(openLabel[mention.kind], { name: mention.name })}
      onClick={(event) => { event.stopPropagation(); onOpen(mention); }}>
      {contents}
    </button>
  );
}
