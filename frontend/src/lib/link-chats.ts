/**
 * Profile link chats (docs/specs/profile-links.md): which people you shared your private profile
 * with from this browser, so the chat's top shows "Private profile shared". The share itself is
 * an end-to-end encrypted peer card sent by the core; this is only the button's memory.
 */
import { observable } from "./store";

const STORAGE = "socialhub-profile-shared";

function load(): Record<string, true> {
  try {
    const saved = JSON.parse(localStorage.getItem(STORAGE) ?? "{}") as Record<string, unknown>;
    return Object.fromEntries(Object.keys(saved).filter((id) => saved[id] === true).map((id) => [id, true as const]));
  } catch {
    return {};
  }
}

export const profileShared = observable({ with: load() });

export function markProfileShared(personId: string) {
  profileShared.with = { ...profileShared.with, [personId]: true };
  try {
    localStorage.setItem(STORAGE, JSON.stringify(profileShared.with));
  } catch {
  }
}
