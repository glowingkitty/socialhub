/** Which community listings are joined, and which events are interested in, applied to every loaded copy. */
import { demo } from "./demo";
import { congressEvents } from "./conference-schedule";

export function applyJoined(ids: string[], interested?: string[]) {
  const joined = new Set(ids);
  const marked = interested && new Set(interested);
  demo.joinedListings = ids;
  for (const event of [...demo.events, ...congressEvents]) {
    if (event.listingSource) { event.going = joined.has(event.id); if (event.going) event.interested = false; }
    if (marked) event.interested = marked.has(event.id) && !event.going;
  }
}

/** The ids marked interested in the encrypted preferences (`i:<id>` entries). */
export const interestedIds = (marks: string[] | undefined) => (marks ?? []).filter((m) => m.startsWith("i:")).map((m) => m.slice(2));
