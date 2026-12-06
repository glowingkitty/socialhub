/**
 * Profile link chats (docs/specs/profile-links.md): the people you asked "We've met in person"
 * from this browser, so the chat's top says it is waiting for them to confirm. The request
 * itself is the normal met request; this is only the button's memory. Once they accept, you're
 * connected and the top goes away.
 */
import { observable } from "./store";

const STORAGE = "socialhub-link-met-asked";

function load(): Record<string, true> {
  try {
    const saved = JSON.parse(localStorage.getItem(STORAGE) ?? "{}") as Record<string, unknown>;
    return Object.fromEntries(Object.keys(saved).filter((id) => saved[id] === true).map((id) => [id, true as const]));
  } catch {
    return {};
  }
}

export const metAsked = observable({ of: load() });

export function markMetAsked(personId: string) {
  metAsked.of = { ...metAsked.of, [personId]: true };
  try {
    localStorage.setItem(STORAGE, JSON.stringify(metAsked.of));
  } catch {
  }
}
