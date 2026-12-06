/**
 * The people in the "+" new-chat chooser ("Say hello to someone"), in order. One rule for web,
 * iOS/iPadOS/macOS and the Watch (Apple: `ChatCandidates.order`, SocialHubKit/ChatCandidates.swift;
 * same test vectors in tests/unit/chat-candidates.spec.ts and ChatCandidatesTests.swift).
 *
 * - Only real people you're connected with: signed in (`live`), live accounts (`acct:` ids)
 *   with `connected`; never demo filler (`isDemoFiller`). The pure demo keeps its connected
 *   sample people so it still works.
 * - People you haven't chatted with yet, or not for a while (no direct-chat message in the last
 *   14 days), come first, the newest connection first (`connectedAt`, else the meeting date;
 *   undated after dated, then by name).
 * - People you chat with regularly (a 1:1 message within 14 days; a demo message without
 *   `sentAt` counts as recent) go last, the least recently chatted first.
 * - The search matches name or username.
 */
import { isDemoFiller } from "./demo-filler";
import type { Conversation, Person } from "./types";

export const RECENT_CHAT_DAYS = 14;
const DAY_MS = 86_400_000;
const LIVE_PREFIX = "acct:";

/** An ISO instant or a plain `YYYY-MM-DD` date (UTC midnight); null when unreadable. */
export function parseCandidateDate(value: string | null | undefined): number | null {
  if (!value) return null;
  const text = /^\d{4}-\d{2}-\d{2}$/.test(value) ? `${value}T00:00:00Z` : value;
  const ms = Date.parse(text);
  return Number.isNaN(ms) ? null : ms;
}

/** When you connected: the core's `connected_at`, else (demo) the meeting date. */
export function connectionTime(person: Person): number | null {
  return parseCandidateDate(person.connectedAt) ?? parseCandidateDate(person.meetingPlace?.date);
}

/** The latest message in your 1:1 chat with them (a message without `sentAt` counts as `now`). */
export function lastDirectChat(personId: string, conversations: Conversation[], now: number): number | null {
  let last: number | null = null;
  for (const chat of conversations) {
    if (chat.group || chat.personIds.length !== 1 || chat.personIds[0] !== personId) continue;
    for (const message of chat.messages) {
      if (message.system) continue;
      const at = message.sentAt ? parseCandidateDate(message.sentAt) ?? now : now;
      if (last === null || at > last) last = at;
    }
  }
  return last;
}

const byName = (a: Person, b: Person) =>
  a.name.localeCompare(b.name, undefined, { sensitivity: "base" }) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);

export function chatCandidates(
  people: Person[],
  conversations: Conversation[],
  { search = "", live, now = new Date() }: { search?: string; live: boolean; now?: Date },
): Person[] {
  const needle = search.trim().toLowerCase();
  const nowMs = now.getTime();
  const shown = people.filter(
    (person) =>
      person.id !== "me" &&
      person.connected &&
      !isDemoFiller(person) &&
      (!live || person.id.startsWith(LIVE_PREFIX)) &&
      (!needle || `${person.name} ${person.handle}`.toLowerCase().includes(needle)),
  );
  const fresh: { person: Person; connected: number | null }[] = [];
  const regular: { person: Person; chatted: number }[] = [];
  for (const person of shown) {
    const chatted = lastDirectChat(person.id, conversations, nowMs);
    if (chatted !== null && nowMs - chatted < RECENT_CHAT_DAYS * DAY_MS) regular.push({ person, chatted });
    else fresh.push({ person, connected: connectionTime(person) });
  }
  fresh.sort((a, b) =>
    a.connected !== null && b.connected !== null
      ? b.connected - a.connected || byName(a.person, b.person)
      : a.connected !== null
        ? -1
        : b.connected !== null
          ? 1
          : byName(a.person, b.person),
  );
  regular.sort((a, b) => a.chatted - b.chatted || byName(a.person, b.person));
  return [...fresh.map((entry) => entry.person), ...regular.map((entry) => entry.person)];
}
