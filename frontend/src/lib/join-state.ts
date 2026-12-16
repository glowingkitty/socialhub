/** Which community listings are joined, applied to every loaded copy of them. */
import { demo } from "./demo";
import { congressEvents } from "./conference-schedule";

export function applyJoined(ids: string[]) {
  const joined = new Set(ids);
  demo.joinedListings = ids;
  for (const event of [...demo.events, ...congressEvents]) if (event.listingSource) event.going = joined.has(event.id);
}
