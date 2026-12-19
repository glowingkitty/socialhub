/**
 * Conference sessions loaded from the server (a parent's schedule, search results). They are not in
 * the events list, so the marks (joined, interested) are applied to them from here
 * (join-state.ts). Leaf module: no imports of the app state.
 */
import type { ConferenceSummary, EventItem } from "./types";

export const sessionCache = new Map<string, EventItem>();
export const conferenceCache = new Map<string, ConferenceSummary>();

/** The sessions loaded for one parent event. */
export const sessionsOf = (parentId: string) => [...sessionCache.values()].filter((session) => session.parentEventId === parentId);
