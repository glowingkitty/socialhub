import { demo } from "#lib/demo";
import { itemProjects } from "#lib/gatherings";
import type { MessageMention, SharedItem } from "#lib/types";
import MentionCard from "./MentionCard";
import SharedPostCard from "./SharedPostCard";
import ChatLinkCard from "./ChatLinkCard";
import "./SharedPostCard.css";

interface Props {
  item: SharedItem;
  /** The message text (the item's link): an unknown event, space or project stays its link card. */
  text: string;
  /** Without it the card is static (previews). */
  onOpen?: (item: SharedItem) => void;
}

/** The mention card of a shared event, space or project, named from the snapshot or this device's lists. */
function gatheringMention(item: Exclude<SharedItem, { kind: "post" }>): MessageMention | undefined {
  const known = item.kind === "project"
    ? itemProjects.get(item.id) ?? demo.projects.find(({ id }) => id === item.id)
    : (item.kind === "event" ? demo.events : demo.spaces).find(({ id }) => id === item.id);
  const name = item.name ?? (known && "name" in known ? String(known.name) : known && "title" in known ? String(known.title) : undefined);
  if (!name) return undefined;
  return { kind: item.kind, id: item.id, name, ...(item.startsAt ? { startsAt: item.startsAt } : {}), ...(item.area ? { area: item.area } : {}) };
}

/** A post, event, space or project shared into a chat (docs/specs/chat-shared-items.md). */
export default function SharedItemCard({ item, text, onOpen }: Props) {
  if (item.kind === "post") return <SharedPostCard item={item} onOpen={() => onOpen?.(item)} />;
  const mention = gatheringMention(item);
  if (!mention) return <ChatLinkCard text={text} />;
  return <MentionCard mention={mention} onOpen={onOpen ? () => onOpen(item) : undefined} />;
}
