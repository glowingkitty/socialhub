/**
 * Calls only between people marked as met (owner, 6 Dec 2026; docs/specs/calls.md "Who can call
 * whom"). The server says per 1:1 chat whether the other person is met (`met` in the chat list,
 * an active connection) and refuses other calls (`403 not_met`). People who chat through a
 * profile link or an accepted message request can write but not call until "We've met in
 * person" is confirmed. Apple: `CallMet` in `Calls.swift` (same wording).
 */
import type { Conversation } from "#lib/types";

export const CALLS_NEED_MET = "Calls are for people you’ve met in person.";

/**
 * Why this chat's call button is locked, or `undefined` when calling is allowed. Chats without
 * the server's answer (the demo, older servers) are callable unless they came through a link.
 */
export function callLockedReason(chat: Pick<Conversation, "met" | "link">): string | undefined {
  const met = chat.met ?? !chat.link;
  if (met) return undefined;
  return chat.link === "received"
    ? `${CALLS_NEED_MET} Tap We’ve met in person in the chat first.`
    : `${CALLS_NEED_MET} Once you’re connected, you can call each other.`;
}
