/**
 * The Chats filter: who (all, close friends, people you've met, groups) and unread only. One
 * list of all chats by default; no profile sections.
 *
 * The choice lives in memory only: it stays while you move around the app and resets to All
 * on every launch (a filter you forgot about never hides chats the next time you open it).
 * Close-friend status is read from your own data on this device; nothing about it is sent.
 * The Apple app mirrors this in `ChatFilter.swift`.
 */
import { relationOf } from "./circle-order";
import { observable } from "./store";
import type { Conversation, Person } from "./types";

export type ChatWho = "all" | "close" | "met" | "groups";
export const CHAT_WHO: { id: ChatWho; label: string }[] = [
  { id: "all", label: "All" },
  { id: "close", label: "Close friends" },
  { id: "met", label: "People you’ve met" },
  { id: "groups", label: "Groups" },
];

export const chatFilter = observable({ who: "all" as ChatWho, unread: false });

/** Close friends: everyone in the chat is one. People you've met: everyone is met or a close friend. */
export function chatMatches(chat: Conversation, who: ChatWho, person: (id: string) => Person | undefined): boolean {
  if (who === "all") return true;
  if (who === "groups") return chat.personIds.length > 1;
  const relations = chat.personIds.map((id) => relationOf(person(id)));
  if (!relations.length) return false;
  return who === "close" ? relations.every((relation) => relation === "close") : relations.every((relation) => relation !== "other");
}

/** How many filters are on (for the badge on the filter button). */
export function activeChatFilters(filter: { who: ChatWho; unread: boolean }) {
  return Number(filter.who !== "all") + Number(filter.unread);
}

/** "Close friends · Unread", for the "Filtered: … · Clear" hint. */
export function chatFilterLabel(filter: { who: ChatWho; unread: boolean }) {
  return [filter.who !== "all" ? CHAT_WHO.find(({ id }) => id === filter.who)!.label : "", filter.unread ? "Unread" : ""]
    .filter(Boolean).join(" · ");
}
