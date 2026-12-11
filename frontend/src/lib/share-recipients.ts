import { recentFixtureChats } from "./fixture-messages";
import { mutualConnections } from "./mutual";
import type { Conversation, ItemAudience, Person } from "./types";

/** A private reference never carries a post key or any of its content. */
export function shareRecipients(
  conversations: Conversation[], people: Person[], audience: ItemAudience,
  author: Person | undefined, own: boolean,
) {
  const eligible = audience === "public" ? null : new Set(
    own ? people.filter((person) => audience === "close" ? person.closeFriend : audience === "met" && person.connected).map(({ id }) => id)
      : audience === "met" ? mutualConnections(author, people).map(({ id }) => id) : [],
  );
  return recentFixtureChats(conversations).filter((chat) =>
    !chat.enrolling && !chat.group?.pending && chat.personIds.length > 0 &&
    (!eligible || chat.personIds.every((id) => eligible.has(id))));
}
