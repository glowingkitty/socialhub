/**
 * The Chats filter: who (all, close friends, people you've met, groups), unread only and
 * unanswered (waiting for your reply, lib/reply-reminders.ts). One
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
import { t } from "./i18n";
import type { PlainKey } from "./chat-actions";

export type ChatWho = "all" | "close" | "met" | "groups";
export const CHAT_WHO: { id: ChatWho; labelKey: PlainKey }[] = [
  { id: "all", labelKey: "chats.filterAll" },
  { id: "close", labelKey: "chats.filterClose" },
  { id: "met", labelKey: "chats.filterMet" },
  { id: "groups", labelKey: "chats.filterGroups" },
];

export const chatFilter = observable({ who: "all" as ChatWho, unread: false, unanswered: false });

/** Close friends: everyone in the chat is one. People you've met: everyone is met or a close friend. */
export function chatMatches(chat: Conversation, who: ChatWho, person: (id: string) => Person | undefined): boolean {
  if (who === "all") return true;
  // A group may have just one other member; one-to-one chats never carry `group`.
  if (who === "groups") return !!chat.group || chat.personIds.length > 1;
  const relations = chat.personIds.map((id) => relationOf(person(id)));
  if (!relations.length) return false;
  return who === "close" ? relations.every((relation) => relation === "close") : relations.every((relation) => relation !== "other");
}

/** How many filters are on (for the badge on the filter button). */
type Filter = { who: ChatWho; unread: boolean; unanswered?: boolean };
export function activeChatFilters(filter: Filter) {
  return Number(filter.who !== "all") + Number(filter.unread) + Number(!!filter.unanswered);
}

/** "Close friends · Unread", for the "Filtered: … · Clear" hint. */
export function chatFilterLabel(filter: Filter) {
  return [filter.who !== "all" ? t(CHAT_WHO.find(({ id }) => id === filter.who)!.labelKey) : "", filter.unread ? t("chats.filterUnread") : "", filter.unanswered ? t("chats.filterUnanswered") : ""]
    .filter(Boolean).join(" · ");
}
