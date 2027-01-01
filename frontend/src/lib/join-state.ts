/** Which community listings are joined, and which events are interested in, applied to every loaded copy. */
import { backend } from "./backend";
import { errorCode } from "./backend/errors";
import { demo } from "./demo";
import { congressEvents } from "./conference-schedule";
import { sessionCache } from "./conference-cache";
import type { EventItem } from "./types";

/** The last interested ids applied (sessions loaded later get the same marks). */
let interestedNow: Set<string> | undefined;

/** Marks one listing (a session from the server) like every other loaded copy. */
export function applyMarksTo(event: EventItem) {
  const joined = new Set(demo.joinedListings ?? []);
  if (event.listingSource) { event.going = joined.has(event.id) || event.going; if (event.going) event.interested = false; }
  if (interestedNow) event.interested = interestedNow.has(event.id) && !event.going;
}

export function applyJoined(ids: string[], interested?: string[]) {
  const joined = new Set(ids);
  const marked = interested && new Set(interested);
  if (marked) interestedNow = marked;
  demo.joinedListings = ids;
  for (const event of [...demo.events, ...congressEvents, ...sessionCache.values()]) {
    if (event.listingSource) { event.going = joined.has(event.id); if (event.going) event.interested = false; }
    if (marked) event.interested = marked.has(event.id) && !event.going;
  }
}

/** The ids marked interested in the encrypted preferences (`i:<id>` entries). */
export const interestedIds = (marks: string[] | undefined) => (marks ?? []).filter((m) => m.startsWith("i:")).map((m) => m.slice(2));

/**
 * Before the first event someone joins without an account: the shared step asks for name, picture and
 * terms once. False when it was closed. The host line stays off until the name reaches the host sealed.
 */
export async function readyToJoin(guest: boolean): Promise<boolean> {
  if (!guest) return true;
  try {
    await backend().ensureIdentity?.("event", { host: false });
    return true;
  } catch (error) {
    if (errorCode(error) === "profile_required") return false;
    throw error;
  }
}
